/* Copyright 2026 btop-qnx8-port contributors

   Licensed under the Apache License, Version 2.0 (the "License");
   you may not use this file except in compliance with the License.
   You may obtain a copy of the License at

       http://www.apache.org/licenses/LICENSE-2.0

   Unless required by applicable law or agreed to in writing, software
   distributed under the License is distributed on an "AS IS" BASIS,
   WITHOUT WARRANTIES OR CONDITIONS OF ANY KIND, either express or implied.
   See the License for the specific language governing permissions and
   limitations under the License.

indent = tab
tab-size = 4
*/

#if defined(__QNX__)

#include <sys/neutrino.h>
#include <sys/procfs.h>
#include <sys/states.h>
#include <sys/syspage.h>
#include <devctl.h>
#include <pthread.h>
#include <sched.h>

#include <algorithm>
#include <bit>
#include <cctype>
#include <cerrno>
#include <cmath>
#include <cstring>
#include <map>
#include <unordered_set>

#include <fmt/format.h>

#include "../btop_config.hpp"
#include "../btop_draw.hpp"
#include "../btop_input.hpp"
#include "../btop_theme.hpp"
#include "../btop_tools.hpp"
#include "btop_qnx_ext.hpp"

using std::string, std::vector;
using namespace Tools;

namespace Cpu {
	extern cpu_info current_cpu;
}

namespace QnxExt {
	std::atomic<int> view{static_cast<int>(View::Procs)};

	namespace {
		std::unordered_map<size_t, proc_ext> procs;
		std::unordered_set<size_t> seen;
		//? previous sutime per (pid << 32 | tid), for per-thread cpu %
		std::unordered_map<uint64_t, uint64_t> old_sutime;
		std::unordered_map<uint64_t, uint64_t> new_sutime;
		uint64_t last_time_ns{};
		uint64_t cycle_time_ns{};
		uint64_t interval_ns{};
		bool threadctl_failed_logged{};

		auto key_of(size_t pid, uint32_t tid) -> uint64_t {
			return (static_cast<uint64_t>(pid) << 32) | tid;
		}

		auto all_cpus_mask() -> uint32_t {
			const int ncpu = std::clamp<int>(_syspage_ptr->num_cpu, 1, 32);
			return ncpu >= 32 ? 0xffffffffu : ((1u << ncpu) - 1u);
		}

		//? Read a thread name with ThreadCtl(_NTO_TCTL_NAME) executed by procfs on the target.
		//? new_name_len = -1 means "read only".
		auto read_thread_name(int fd, uint32_t tid) -> string {
			procfs_threadctl tc{};
			tc.tid = tid;
			tc.cmd = _NTO_TCTL_NAME;
			auto* tn = reinterpret_cast<struct _thread_name*>(tc.data);
			tn->new_name_len = -1;
			tn->name_buf_len = _NTO_THREAD_NAME_MAX;
			if (devctl(fd, DCMD_PROC_THREADCTL, &tc, sizeof(tc), nullptr) != EOK) return {};
			return string(tn->name_buf, strnlen(tn->name_buf, _NTO_THREAD_NAME_MAX));
		}

		//? Read the runmask with _NTO_TCTL_RUNMASK_GET_AND_SET_INHERIT.
		//? Both masks are passed as zero, which leaves them unchanged and returns the current values.
		auto read_runmask(int fd, uint32_t tid, uint32_t& mask) -> bool {
			const int words = RMSK_SIZE(_syspage_ptr->num_cpu);
			if (sizeof(struct _thread_runmask) + 2 * words * sizeof(unsigned) > sizeof(procfs_threadctl::data)) return false;
			procfs_threadctl tc{};
			tc.tid = tid;
			tc.cmd = _NTO_TCTL_RUNMASK_GET_AND_SET_INHERIT;
			auto* rm = reinterpret_cast<struct _thread_runmask*>(tc.data);
			rm->size = words;
			const int rc = devctl(fd, DCMD_PROC_THREADCTL, &tc, sizeof(tc), nullptr);
			if (rc != EOK) {
				if (not threadctl_failed_logged) {
					Logger::warning(fmt::format("QnxExt: DCMD_PROC_THREADCTL(runmask) failed: {}", strerror(rc)));
					threadctl_failed_logged = true;
				}
				return false;
			}
			mask = reinterpret_cast<const unsigned*>(rm + 1)[0];
			return true;
		}

		auto pid_name(size_t pid, const vector<Proc::proc_info>& plist) -> string {
			auto it = std::ranges::find(plist, pid, &Proc::proc_info::pid);
			if (it != plist.end()) return it->name;
			//? PID 1 is the microkernel + process manager; it is hidden from the list by proc_filter_kernel
			return pid == 1 ? "procnto" : string{};
		}

		auto thread_label(const thread_info& t) -> string {
			return t.name.empty() ? "tid " + std::to_string(t.tid) : t.name;
		}

		auto is_ipc_blocked(uint8_t state) -> bool {
			return state == STATE_SEND or state == STATE_REPLY;
		}

		//? Colors come from the active theme's gradients, so the views follow theme changes:
		//? running = proc_misc, ready = cpu, IPC wait = download, sync wait = cached, sleeping = inactive
		auto state_color(uint8_t state) -> string {
			switch (state) {
				case STATE_RUNNING: return Theme::c("proc_misc");
				case STATE_READY: return Theme::g("cpu").at(60);
				case STATE_SEND:
				case STATE_REPLY: return Theme::g("download").at(100);
				case STATE_RECEIVE: return Theme::g("download").at(45);
				case STATE_MUTEX:
				case STATE_CONDVAR:
				case STATE_SEM:
				case STATE_JOIN:
				case STATE_RWLOCK_READ:
				case STATE_RWLOCK_WRITE:
				case STATE_BARRIER: return Theme::g("cached").at(100);
				case STATE_DEAD:
				case STATE_STOPPED: return Theme::g("temp").at(100);
				default: return Theme::c("inactive_fg");
			}
		}

		auto policy_color(uint8_t policy) -> string {
			switch (policy) {
				case SCHED_FIFO: return Theme::g("temp").at(60);
				case SCHED_SPORADIC: return Theme::g("available").at(100);
				default: return Theme::c("main_fg");
			}
		}

		//? Short lower-case state names for the summary in the detail box
		auto state_short(uint8_t state) -> string {
			switch (state) {
				case STATE_RUNNING: return "run";
				case STATE_READY: return "ready";
				case STATE_NANOSLEEP: return "sleep";
				default: {
					string s = state_name(state);
					std::ranges::transform(s, s.begin(), [](unsigned char ch) { return static_cast<char>(std::tolower(ch)); });
					return s;
				}
			}
		}

		auto blocked_time(uint64_t ns) -> string {
			if (ns < 1'000'000'000ull) return {};
			const uint64_t s = ns / 1'000'000'000ull;
			if (s < 120) return std::to_string(s) + "s";
			if (s < 7200) return std::to_string(s / 60) + "m";
			return std::to_string(s / 3600) + "h";
		}

		//? True if the runmask allows exactly one CPU
		auto single_core(const thread_info& t) -> bool {
			return t.runmask_known and t.runmask != 0 and (t.runmask & (t.runmask - 1)) == 0;
		}

		auto clear_row(int row, int x, int width) -> string {
			return Mv::to(row, x + 1) + string(std::max(0, width - 2), ' ') + Mv::to(row, x + 1);
		}
	}

	//* ---------------------------------------------------------------- collection

	void begin_cycle(uint64_t time_now_ns) {
		cycle_time_ns = time_now_ns;
		interval_ns = (last_time_ns == 0 or time_now_ns <= last_time_ns) ? 0 : time_now_ns - last_time_ns;
		seen.clear();
		new_sutime.clear();
	}

	void collect_process(int ctl_fd, size_t pid) {
		if (ctl_fd < 0) return;
		seen.insert(pid);
		auto& ext = procs[pid];

		//? Keep names of threads we already know, reading them is comparatively expensive
		std::unordered_map<uint32_t, string> known_names;
		for (auto& t : ext.threads) known_names.emplace(t.tid, std::move(t.name));
		ext.threads.clear();

		//? DCMD_PROC_TIDSTATUS returns the first thread with tid >= the requested tid
		uint32_t next_tid = 1;
		for (int guard = 0; guard < 65536; guard++) {
			procfs_status st{};
			st.tid = next_tid;
			if (devctl(ctl_fd, DCMD_PROC_TIDSTATUS, &st, sizeof(st), nullptr) != EOK) break;
			if (static_cast<uint32_t>(st.tid) < next_tid) break;

			thread_info t;
			t.tid = static_cast<uint32_t>(st.tid);
			t.state = st.state;
			t.priority = st.priority;
			t.real_priority = st.real_priority;
			t.policy = st.policy;
			t.last_cpu = st.last_cpu;
			t.sutime = st.sutime;
			t.nsec_since_block = st.nsec_since_block;
			switch (st.state) {
				case STATE_SEND:
				case STATE_REPLY:
					t.blocked_pid = st.blocked.connect.pid;
					t.blocked_chid = st.blocked.connect.chid;
					break;
				case STATE_RECEIVE:
					t.blocked_chid = st.blocked.channel.chid;
					break;
				case STATE_MUTEX:
				case STATE_CONDVAR:
				case STATE_SEM:
					t.blocked_sync = st.blocked.sync.sync;   // sync object address (same as pidin)
					break;
				case STATE_JOIN:
					t.blocked_tid = static_cast<uint32_t>(st.blocked.join.tid);
					break;
				default:
					break;
			}

			if (auto it = known_names.find(t.tid); it != known_names.end()) t.name = std::move(it->second);
			else t.name = read_thread_name(ctl_fd, t.tid);
			t.runmask_known = read_runmask(ctl_fd, t.tid, t.runmask);

			//? Per thread cpu usage over the last interval
			const uint64_t key = key_of(pid, t.tid);
			new_sutime[key] = t.sutime;
			if (auto old = old_sutime.find(key); old != old_sutime.end() and interval_ns > 0 and t.sutime >= old->second)
				t.cpu_p = std::clamp(100.0 * static_cast<double>(t.sutime - old->second) / static_cast<double>(interval_ns), 0.0, 100.0);

			ext.threads.push_back(std::move(t));
			next_tid = static_cast<uint32_t>(st.tid) + 1;
		}

		//? Channels owned by the process and their queue depths
		procfs_channel chans[64]{};
		int nchan = 0;
		ext.channels.clear();
		ext.channels_known = (devctl(ctl_fd, DCMD_PROC_CHANNELS, chans, sizeof(chans), &nchan) == EOK);
		if (ext.channels_known) {
			nchan = std::clamp(nchan, 0, 64);
			for (int i = 0; i < nchan; i++) {
				ext.channels.push_back({static_cast<int>(chans[i].chid), chans[i].send_queue_depth,
					chans[i].receive_queue_depth, chans[i].reply_queue_depth, chans[i].pulse_queue_depth});
			}
		}
	}

	void end_cycle() {
		std::erase_if(procs, [](const auto& p) { return not seen.contains(p.first); });
		old_sutime.swap(new_sutime);
		last_time_ns = cycle_time_ns;
	}

	auto get(size_t pid) -> const proc_ext* {
		auto it = procs.find(pid);
		return it != procs.end() ? &it->second : nullptr;
	}

	//* ---------------------------------------------------------------- formatting

	auto state_name(uint8_t state) -> string {
		static const std::unordered_map<uint8_t, string> names = {
			{STATE_DEAD, "DEAD"}, {STATE_RUNNING, "RUNNING"}, {STATE_READY, "READY"},
			{STATE_STOPPED, "STOPPED"}, {STATE_SEND, "SEND"}, {STATE_RECEIVE, "RECEIVE"},
			{STATE_REPLY, "REPLY"}, {STATE_MQ_SEND, "MQ_SEND"}, {STATE_MQ_RECEIVE, "MQ_RECV"},
			{STATE_WAITPAGE, "WAITPAGE"}, {STATE_SIGSUSPEND, "SIGSUSP"}, {STATE_SIGWAITINFO, "SIGWAIT"},
			{STATE_NANOSLEEP, "NANOSLEEP"}, {STATE_MUTEX, "MUTEX"}, {STATE_CONDVAR, "CONDVAR"},
			{STATE_JOIN, "JOIN"}, {STATE_INTR, "INTR"}, {STATE_SEM, "SEM"},
			{STATE_WAITCTX, "WAITCTX"}, {STATE_RWLOCK_READ, "RWLOCK_R"}, {STATE_RWLOCK_WRITE, "RWLOCK_W"},
			{STATE_BARRIER, "BARRIER"}, {STATE_PIPE, "PIPE"}, {STATE_CREATE, "CREATE"},
			{STATE_DESTROY, "DESTROY"}, {STATE_MUON_MUTEX, "MUON_MTX"}, {STATE_TRACEBUFFER, "TRACEBUF"},
			{STATE_INTR_ATTACH_EV, "INTR_ATT"}, {STATE_TIMER_DELEGATE, "TIMER_DLG"}, {STATE_SEND_NOTIFY, "SEND_NTFY"},
		};
		auto it = names.find(state);
		return it != names.end() ? it->second : "STATE_" + std::to_string(state);
	}

	auto policy_char(uint8_t policy) -> char {
		switch (policy) {
			case SCHED_FIFO: return 'f';
			case SCHED_RR: return 'r';
			case SCHED_OTHER: return 'o';
			case SCHED_SPORADIC: return 's';
			default: return '?';
		}
	}

	auto prio_string(const thread_info& t) -> string {
		string s = std::to_string(t.priority) + policy_char(t.policy);
		if (t.real_priority != t.priority) s += '/' + std::to_string(t.real_priority);
		return s;
	}

	auto runmask_string(const thread_info& t) -> string {
		if (not t.runmask_known) return "?";
		const uint32_t all = all_cpus_mask();
		if ((t.runmask & all) == all) return "all";
		return fmt::format("{:#x}", t.runmask);
	}

	auto blocked_string(const thread_info& t, const vector<Proc::proc_info>& plist) -> string {
		string s;
		switch (t.state) {
			case STATE_SEND:
			case STATE_REPLY: {
				if (t.blocked_pid > 0) {
					const string name = pid_name(static_cast<size_t>(t.blocked_pid), plist);
					s = "→ " + (name.empty() ? string("pid") : name) + '(' + std::to_string(t.blocked_pid) + ") ch" + std::to_string(t.blocked_chid);
				}
				break;
			}
			case STATE_RECEIVE:
				s = "on ch" + std::to_string(t.blocked_chid);
				break;
			case STATE_MUTEX:
			case STATE_CONDVAR:
			case STATE_SEM:
				//? Some sync objects (e.g. io-sock's semaphores) report no user address
				if (t.blocked_sync != 0) s = fmt::format("@{:#x}", t.blocked_sync);
				break;
			case STATE_JOIN:
				s = "tid " + std::to_string(t.blocked_tid);
				break;
			default:
				break;
		}
		if (const string bt = blocked_time(t.nsec_since_block); not bt.empty()) s += (s.empty() ? "" : " ") + bt;
		return s;
	}

	auto main_prio(size_t pid) -> string {
		const auto* ext = get(pid);
		if (ext == nullptr or ext->threads.empty()) return "?";
		return prio_string(ext->threads.front());
	}

	namespace {
		//? A run of text with one color; the visible width is tracked separately from escape codes
		struct seg_builder {
			string out;
			int used = 0;
			int width;
			explicit seg_builder(int w) : width(w) {}

			//? Append one segment if it fits completely, with a divider before it when not first
			auto add(const vector<std::pair<string, string>>& parts) -> bool {
				int len = 0;
				for (const auto& p : parts) len += static_cast<int>(ulen(p.second));
				const int sep = used > 0 ? 3 : 0;
				if (used + sep + len > width) return false;
				if (sep) out += Theme::c("div_line") + " │ ";
				for (const auto& [color, text] : parts) out += color + text;
				used += sep + len;
				return true;
			}

			auto finish() -> string {
				return out + string(static_cast<size_t>(std::max(0, width - used)), ' ') + Fx::reset;
			}
		};

		//? Colored text that never exceeds `width` visible columns: pieces that don't fit are skipped
		//? whole, so a line can never wrap into a neighbouring box
		struct line_builder {
			string out;
			int used = 0;
			int width;
			bool full = false;
			explicit line_builder(int w) : width(w) {}

			auto put(const string& color, const string& text) -> line_builder& {
				const int len = static_cast<int>(ulen(text));
				if (full or used + len > width) { full = true; return *this; }
				out += color + text;
				used += len;
				return *this;
			}
		};
	}

	auto detail_line(size_t pid, const vector<Proc::proc_info>& plist, int width) -> string {
		const auto* ext = get(pid);
		if (ext == nullptr or ext->threads.empty() or width < 10) return string(static_cast<size_t>(std::max(0, width)), ' ');
		const auto& t = ext->threads.front();
		const string label = Theme::c("inactive_fg");
		const string value = Theme::c("main_fg");
		seg_builder b(width);

		//? 1. main thread state and what it is waiting for (always shown)
		const string blk = blocked_string(t, plist);
		b.add({{Theme::c("title") + Fx::b, "QNX "}, {Fx::ub + state_color(t.state) + Fx::b, state_name(t.state)},
			{Fx::ub + state_color(t.state), blk.empty() ? "" : ' ' + blk}});
		//? 2. priority and policy
		b.add({{label, "prio "}, {policy_color(t.policy), prio_string(t)}});
		//? 3. cpu placement
		b.add({{label, "cpu "}, {value, std::to_string(t.last_cpu)}, {label, " mask "},
			{single_core(t) ? Theme::g("cached").at(70) : value, runmask_string(t)}});
		//? 4. channels and queue depths
		if (ext->channels_known) {
			unsigned snd = 0, rcv = 0, rep = 0;
			for (const auto& c : ext->channels) { snd += c.send_q; rcv += c.receive_q; rep += c.reply_q; }
			vector<std::pair<string, string>> parts = {{label, "chan "}, {value, std::to_string(ext->channels.size())}};
			if (snd + rcv + rep > 0)
				parts.push_back({label, fmt::format(" snd {} rcv {} rep {}", snd, rcv, rep)});
			b.add(parts);
		}
		//? 5. states of all threads, most frequent first
		if (ext->threads.size() > 1) {
			std::map<uint8_t, int> counts;
			for (const auto& th : ext->threads) counts[th.state]++;
			vector<std::pair<uint8_t, int>> sorted(counts.begin(), counts.end());
			std::ranges::stable_sort(sorted, [](const auto& a, const auto& b) { return a.second > b.second; });
			vector<std::pair<string, string>> parts;
			for (size_t i = 0; i < sorted.size(); i++) {
				parts.push_back({value, (i ? " " : "") + std::to_string(sorted[i].second)});
				parts.push_back({state_color(sorted[i].first), ' ' + state_short(sorted[i].first)});
			}
			//? Drop the rarest states until it fits
			while (not parts.empty() and not b.add(parts)) {
				parts.pop_back();
				parts.pop_back();
			}
		}
		return b.finish();
	}

	//* ---------------------------------------------------------------- rt-safe

	namespace {
		string rt_badge;
	}

	auto apply_rt_safe(int priority) -> bool {
		int policy = SCHED_RR;
		struct sched_param sp{};
		int rc = pthread_getschedparam(pthread_self(), &policy, &sp);
		if (rc != EOK) {
			Logger::warning(fmt::format("QnxExt: --rt-safe: pthread_getschedparam failed: {}", strerror(rc)));
			return false;
		}
		const int old_prio = sp.sched_priority;
		sp.sched_priority = std::max(priority, sched_get_priority_min(policy));
		rc = pthread_setschedparam(pthread_self(), policy, &sp);
		if (rc != EOK) {
			Logger::warning(fmt::format("QnxExt: --rt-safe: pthread_setschedparam({}) failed: {}", sp.sched_priority, strerror(rc)));
			return false;
		}
		//? Read back what the kernel actually applied, the badge shows the real value
		if (pthread_getschedparam(pthread_self(), &policy, &sp) != EOK) return false;
		rt_badge = fmt::format("QNX rt-safe {}{}", sp.sched_priority, policy_char(static_cast<uint8_t>(policy)));
		Logger::info(fmt::format("QnxExt: --rt-safe: priority {} -> {}{}", old_prio, sp.sched_priority, policy_char(static_cast<uint8_t>(policy))));
		return true;
	}

	auto rt_safe_badge() -> string {
		return rt_badge;
	}

	//* ---------------------------------------------------------------- views

	void toggle_view(View v) {
		view = (view.load() == static_cast<int>(v)) ? static_cast<int>(View::Procs) : static_cast<int>(v);
	}

	namespace {
		//? Thread view selection state; written by the input thread, read by the runner thread
		std::atomic<int> sel_index{0};      // index into the thread list of the target process
		std::atomic<int> sel_start{0};      // first visible thread
		std::atomic<int> sel_count{0};      // threads in the last drawn list
		std::atomic<int> sel_rows{1};       // visible thread rows in the last drawn list
		int sel_target = 0;                 // pid the selection belongs to (runner thread only)
	}

	auto thread_select(std::string_view key) -> bool {
		if (view.load() != static_cast<int>(View::Threads)) return false;
		const int count = sel_count.load(), rows = std::max(1, sel_rows.load());
		if (count == 0) return true;
		int i = sel_index.load();
		if (key == "up") i--;
		else if (key == "down") i++;
		else if (key == "page_up") i -= rows;
		else if (key == "page_down") i += rows;
		else if (key == "home") i = 0;
		else if (key == "end") i = count - 1;
		else return false;
		i = std::clamp(i, 0, count - 1);
		int start = sel_start.load();
		if (i < start) start = i;
		else if (i >= start + rows) start = i - rows + 1;
		sel_index = i;
		sel_start = std::clamp(start, 0, std::max(0, count - rows));
		return true;
	}

	namespace {
		auto cpu_text(double p) -> string {
			return p >= 10.0 ? fmt::format("{:.0f}", p) : fmt::format("{:.1f}", p);
		}

		auto draw_threads(const vector<Proc::proc_info>& plist, int x, int y, int width, int height) -> string {
			string out;
			const int target = Config::getB("show_detailed") ? Config::getI("detailed_pid") : Proc::selected_pid;
			const int rows = height - 4;   // title + labels take two rows
			const string target_name = target > 0 ? pid_name(static_cast<size_t>(target), plist) : string{};
			const auto* ext = target > 0 ? get(static_cast<size_t>(target)) : nullptr;

			//? Title row
			{
				line_builder t(width - 2);
				t.put(Theme::c("title") + Fx::b, "Threads").put(Fx::ub, "");
				if (ext != nullptr)
					t.put(Theme::c("main_fg") + Fx::b, "  " + target_name).put(Fx::ub, "")
						.put(Theme::c("inactive_fg"), ' ' + std::to_string(target));
				t.put(Theme::c("inactive_fg"), "  ·  ").put(Theme::c("hi_fg") + Fx::b, "T").put(Fx::ub + Theme::c("inactive_fg"), " back");
				if (ext != nullptr) {
					const size_t n = ext->threads.size();
					t.put(Theme::c("inactive_fg"), fmt::format("  ·  {} thread{}", n, n == 1 ? "" : "s"));
					//? Channels owned by the process with their queue depths: who is waiting on this server
					if (ext->channels_known and not ext->channels.empty()) {
						t.put(Theme::c("inactive_fg"), "  · ");
						for (const auto& c : ext->channels) {
							string q;
							if (c.send_q) q += fmt::format(" snd {}", c.send_q);
							if (c.receive_q) q += fmt::format(" rcv {}", c.receive_q);
							if (c.reply_q) q += fmt::format(" rep {}", c.reply_q);
							if (c.pulse_q) q += fmt::format(" pulse {}", c.pulse_q);
							t.put(Theme::g("download").at(45), " ch" + std::to_string(c.chid));
							if (not q.empty()) t.put(Theme::g("download").at(100), q);
							t.put("", " ");
						}
					}
				}
				out += clear_row(y + 1, x, width) + t.out + Fx::reset;
			}

			//? Column layout: on narrow boxes columns are dropped by importance so a row never
			//? exceeds the box (cpu meter, then a shorter name, then mask, last cpu, cpu%)
			constexpr int bar_w = 8;
			constexpr int min_wait = 12;
			const int avail = width - 2;
			int name_w = std::clamp(width / 6, 10, 18);
			bool show_bar = true, show_mask = true, show_cpu = true, show_pct = true;
			auto fixed_w = [&] {
				return 6 + name_w + 1 + 10 + 7 + (show_cpu ? 4 : 0) + (show_mask ? 6 : 0)
					+ (show_bar ? 1 + bar_w : 0) + (show_pct ? 5 : 0) + 2;
			};
			if (fixed_w() + min_wait > avail) show_bar = false;
			if (fixed_w() + min_wait > avail) name_w = std::max(8, name_w - 4);
			if (fixed_w() + min_wait > avail) show_mask = false;
			if (fixed_w() + min_wait > avail) show_cpu = false;
			if (fixed_w() + min_wait > avail) show_pct = false;
			const int blk_w = std::max(0, avail - fixed_w());

			out += clear_row(y + 2, x, width) + Theme::c("title") + Fx::b
				+ rjust("Tid", 5) + ' ' + ljust("Name", name_w) + ' ' + ljust("State", 10) + rjust("Prio", 7)
				+ (show_cpu ? rjust("CPU", 4) : "") + (show_mask ? rjust("Mask", 6) : "")
				+ (show_bar ? ' ' + ljust("Cpu%", bar_w + (show_pct ? 5 : 0)) : (show_pct ? rjust("Cpu%", 5) : ""))
				+ "  " + ljust("Waiting for", blk_w) + Fx::ub;

			int row = 0;
			if (ext == nullptr) {
				out += clear_row(y + 3, x, width) + Theme::c("inactive_fg")
					+ uresize("Select a process with the arrow keys (or open it with Enter), then press T.", static_cast<size_t>(width - 2));
				row = 1;
			}
			else {
				static Draw::Meter bar;
				static int bar_width = 0;
				if (bar_width != bar_w) { bar = Draw::Meter{bar_w, "cpu"}; bar_width = bar_w; }
				const int count = static_cast<int>(ext->threads.size());
				//? Reset the selection when another process is shown; keep it valid when threads exit
				if (sel_target != target) {
					sel_target = target;
					sel_index = 0;
					sel_start = 0;
				}
				sel_count = count;
				sel_rows = rows;
				const int sel = std::clamp(sel_index.load(), 0, std::max(0, count - 1));
				int start = std::clamp(sel_start.load(), 0, std::max(0, count - rows));
				if (sel < start) start = sel;
				else if (sel >= start + rows) start = sel - rows + 1;
				sel_index = sel;
				sel_start = start;

				for (int i = start; i < count and row < rows; i++, row++) {
					const auto& t = ext->threads[static_cast<size_t>(i)];
					const bool selected = (i == sel);
					//? On the selected row every color is replaced by the theme's selection colors
					auto col = [&](const string& c) -> string { return selected ? Theme::c("selected_fg") : c; };
					const string mask = runmask_string(t);
					out += clear_row(y + 3 + row, x, width) + Fx::reset
						+ (selected ? Theme::c("selected_bg") + Theme::c("selected_fg") + Fx::b + string(static_cast<size_t>(width - 2), ' ') + Mv::l(width - 2) : "")
						+ col(Theme::c("inactive_fg")) + rjust(std::to_string(t.tid), 5) + ' '
						+ col(t.name.empty() ? Theme::c("inactive_fg") : Theme::c("main_fg")) + ljust(thread_label(t), name_w, true) + ' '
						+ col(state_color(t.state)) + ljust(state_name(t.state), 10)
						+ col(policy_color(t.policy)) + rjust(prio_string(t), 7)
						+ (show_cpu ? col(Theme::c("main_fg")) + rjust(std::to_string(t.last_cpu), 4) : "")
						+ (show_mask ? col(mask == "all" ? Theme::c("inactive_fg") : Theme::g("cached").at(70)) + rjust(mask, 6) : "")
						+ (show_bar ? ' ' + bar(static_cast<int>(std::round(t.cpu_p))) + (selected ? Theme::c("selected_bg") : "") : "")
						+ (show_pct ? col(Theme::c("main_fg")) + rjust(cpu_text(t.cpu_p), 5) : "") + "  "
						+ col(state_color(t.state)) + ljust(blocked_string(t, plist), static_cast<size_t>(blk_w), true) + Fx::reset;
				}

				//? Scroll position on the right edge of the label row, like the process list counter
				if (count > rows) {
					const string pos = fmt::format(" {}-{}/{} ", start + 1, std::min(count, start + rows), count);
					out += Mv::to(y + 2, x + width - 1 - static_cast<int>(pos.size())) + Theme::c("inactive_fg") + pos;
				}
			}
			for (; row < rows; row++) out += clear_row(y + 3 + row, x, width);
			return out + Fx::reset;
		}

		struct core_item {
			const thread_info* t;
			size_t pid;
		};

		auto draw_cores(const vector<Proc::proc_info>& plist, int x, int y, int width, int height) -> string {
			string out;
			const int ncpu = std::max<long>(1, Shared::coreCount);
			const int rows = height - 3;
			const int inner = width - 2;

			//? Title row with legend; the back hint goes first so it survives on narrow boxes
			{
				line_builder t(inner);
				t.put(Theme::c("title") + Fx::b, "Cores").put(Fx::ub + Theme::c("inactive_fg"), "  ·  ")
					.put(Theme::c("hi_fg") + Fx::b, "C").put(Fx::ub + Theme::c("inactive_fg"), " back  ·  ")
					.put(Theme::g("cached").at(70), "*").put(Theme::c("inactive_fg"), " pinned  ")
					.put(Theme::c("main_fg"), "~").put(Theme::c("inactive_fg"), " may migrate  ·  ")
					.put(Theme::c("inactive_fg"), "threads grouped by the CPU they last ran on");
				out += clear_row(y + 1, x, width) + t.out + Fx::reset;
			}

			//? Group threads by last cpu; collect pinned threads and IPC statistics on the way
			vector<vector<core_item>> per_core(static_cast<size_t>(ncpu));
			vector<core_item> pinned;
			int ipc_blocked = 0, receiving = 0, total_threads = 0;
			for (const auto& [pid, ext] : procs) {
				for (const auto& t : ext.threads) {
					total_threads++;
					if (is_ipc_blocked(t.state)) ipc_blocked++;
					if (t.state == STATE_RECEIVE) receiving++;
					if (single_core(t)) pinned.push_back({&t, pid});
					if (t.last_cpu >= ncpu) continue;
					if (t.cpu_p < 0.5 and t.state != STATE_RUNNING) continue;
					per_core[t.last_cpu].push_back({&t, pid});
				}
			}

			static Draw::Meter meter;
			static int meter_w = 0;
			const int mw = std::clamp(inner / 8, 8, 16);
			if (meter_w != mw) { meter = Draw::Meter{mw, "cpu"}; meter_w = mw; }
			const int head_w = 4 + mw + 6;
			const int item_w = std::max(10, inner - head_w);

			//? One "name[proc] cpu% prio mark" item, shrunk to max_w columns if needed:
			//? first the process name goes, then the thread name is shortened, then the priority
			auto item_text = [&](const core_item& it, int core, int max_w) -> std::pair<string, int> {
				const bool here = single_core(*it.t) and it.t->runmask == (1u << core);
				const string pname = pid_name(it.pid, plist);
				string name = thread_label(*it.t);
				string proc = '[' + (pname.empty() ? std::to_string(it.pid) : pname) + ']';
				const string cpu = ' ' + cpu_text(it.t->cpu_p) + '%';
				string prio = ' ' + prio_string(*it.t);
				const string mark = here ? "*" : (single_core(*it.t) ? "" : "~");
				auto total = [&] { return static_cast<int>(ulen(name) + ulen(proc) + ulen(cpu) + ulen(prio) + ulen(mark)) + 3; };
				if (total() > max_w) proc.clear();
				if (total() > max_w) name = uresize(name, static_cast<size_t>(std::max(3, static_cast<int>(ulen(name)) - (total() - max_w))));
				if (total() > max_w) prio.clear();
				const int len = total();
				string s = (it.t->state == STATE_RUNNING ? Theme::c("proc_misc") + Fx::b : Theme::c("main_fg")) + name + Fx::ub
					+ Theme::c("inactive_fg") + proc
					+ Theme::g("cpu").at(std::clamp(static_cast<int>(it.t->cpu_p), 0, 100)) + cpu
					+ policy_color(it.t->policy) + prio
					+ (here ? Theme::g("cached").at(70) : Theme::c("main_fg")) + mark + "   ";
				return {s, len};
			};

			int row = 0;
			auto line = [&](const string& s) { if (row < rows) out += clear_row(y + 2 + row, x, width) + s; row++; };

			//? One line per core (more if it has many busy threads and there is room)
			const int spare_lines = std::max(0, rows - ncpu - 5);
			int extra_used = 0;
			for (int c = 0; c < ncpu; c++) {
				auto& items = per_core[static_cast<size_t>(c)];
				std::ranges::sort(items, [](const auto& a, const auto& b) { return a.t->cpu_p > b.t->cpu_p; });
				long long load = 0;
				if (static_cast<size_t>(c) < Cpu::current_cpu.core_percent.size() and not Cpu::current_cpu.core_percent[c].empty())
					load = Cpu::current_cpu.core_percent[c].back();
				string head = Theme::c("title") + Fx::b + ljust("C" + std::to_string(c), 4) + Fx::ub
					+ meter(static_cast<int>(load)) + Theme::g("cpu").at(std::clamp(static_cast<int>(load), 0, 100))
					+ rjust(std::to_string(load) + "%", 5) + ' ';
				size_t idx = 0;
				bool first = true;
				do {
					string s = first ? head : string(static_cast<size_t>(head_w), ' ');
					int used = 0;
					if (items.empty())
						s += Theme::c("inactive_fg") + uresize("no thread above 0.5%", static_cast<size_t>(item_w));
					while (idx < items.size()) {
						//? The first item of a line is shrunk to fit; later items wrap to the next line
						auto [txt, len] = item_text(items[idx], c, used == 0 ? item_w : 1 << 20);
						if (used + len > item_w and used > 0) break;
						s += txt;
						used += len;
						idx++;
					}
					line(s);
					if (not first) extra_used++;
					first = false;
				} while (idx < items.size() and extra_used < spare_lines);
			}

			//? Pinned threads: the affinity configuration of the system at a glance
			line("");
			{
				line_builder t(inner);
				t.put(Theme::c("title") + Fx::b, "Pinned threads").put(Fx::ub + Theme::c("inactive_fg"),
					fmt::format("  ({} of {} threads have a single-CPU runmask)", pinned.size(), total_threads));
				line(t.out);
			}
			std::ranges::sort(pinned, [](const auto& a, const auto& b) { return a.t->runmask < b.t->runmask; });
			{
				string s;
				int used = 0;
				for (const auto& it : pinned) {
					const int cpu = std::countr_zero(it.t->runmask);
					const string pname = pid_name(it.pid, plist);
					const string head = "C" + std::to_string(cpu) + " ← ";
					string name = thread_label(*it.t);
					string proc = '[' + (pname.empty() ? std::to_string(it.pid) : pname) + ']';
					auto len_of = [&] { return static_cast<int>(ulen(head) + ulen(name) + ulen(proc)) + 3; };
					//? An entry wider than the whole line is shrunk: process name first, then thread name
					if (len_of() > inner) proc.clear();
					if (len_of() > inner) name = uresize(name, static_cast<size_t>(std::max(3, inner - static_cast<int>(ulen(head)) - 3)));
					const int len = len_of();
					if (used + len > inner and used > 0) { line(s); s.clear(); used = 0; }
					s += Theme::g("cached").at(70) + "C" + std::to_string(cpu) + Theme::c("inactive_fg") + " ← "
						+ Theme::c("main_fg") + name + Theme::c("inactive_fg") + proc + "   ";
					used += len;
				}
				line(pinned.empty() ? Theme::c("inactive_fg") + "none" : s);
			}

			//? Microkernel message passing at a glance
			{
				line_builder t(inner);
				t.put(Theme::c("title") + Fx::b, "IPC").put(Fx::ub, "  ")
					.put(Theme::g("download").at(100), std::to_string(ipc_blocked))
					.put(Theme::c("inactive_fg"), " threads blocked in SEND/REPLY")
					.put(Theme::c("inactive_fg"), "  ·  ")
					.put(Theme::g("download").at(45), std::to_string(receiving))
					.put(Theme::c("inactive_fg"), " server threads waiting in RECEIVE");
				line(t.out);
			}

			for (; row < rows; row++) out += clear_row(y + 2 + row, x, width);
			return out + Fx::reset;
		}
	}

	auto draw_view(const vector<Proc::proc_info>& plist, int x, int y, int width, int height) -> string {
		switch (static_cast<View>(view.load())) {
			case View::Threads: return draw_threads(plist, x, y, width, height);
			case View::Cores: return draw_cores(plist, x, y, width, height);
			default: return {};
		}
	}

	auto view_buttons(int row, int min_col, int max_col) -> string {
		const int v = view.load();
		constexpr int len = 9 + 7;   // "┐Threads┌" + "┐Cores┌"
		const int start = max_col - len + 1;
		if (start < min_col) {
			Input::mouse_mappings.erase("T");
			Input::mouse_mappings.erase("C");
			return {};
		}
		const string& box = Theme::c("proc_box");
		auto btn = [&](char key, const string& rest, bool active) {
			return box + Symbols::title_left + (active ? Fx::b : "") + Theme::c("hi_fg") + key
				+ Theme::c("title") + rest + Fx::ub + box + Symbols::title_right;
		};
		Input::mouse_mappings["T"] = {row, start + 1, 1, 7};
		Input::mouse_mappings["C"] = {row, start + 10, 1, 5};
		return Mv::to(row, start) + btn('T', "hreads", v == static_cast<int>(View::Threads))
			+ btn('C', "ores", v == static_cast<int>(View::Cores));
	}
}

#endif // __QNX__
