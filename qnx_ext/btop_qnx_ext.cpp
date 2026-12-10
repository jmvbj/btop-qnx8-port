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
#include <cerrno>
#include <cstring>
#include <map>
#include <unordered_set>

#include <fmt/format.h>

#include "../btop_config.hpp"
#include "../btop_draw.hpp"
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

		auto state_color(uint8_t state) -> const string& {
			if (state == STATE_RUNNING) return Theme::c("proc_misc");
			if (is_ipc_blocked(state)) return Theme::c("hi_fg");
			if (state == STATE_READY) return Theme::c("title");
			return Theme::c("main_fg");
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
					s = "-> " + (name.empty() ? string("pid") : name) + '(' + std::to_string(t.blocked_pid) + ") ch" + std::to_string(t.blocked_chid);
				}
				break;
			}
			case STATE_RECEIVE:
				s = "on ch" + std::to_string(t.blocked_chid);
				break;
			case STATE_MUTEX:
			case STATE_CONDVAR:
			case STATE_SEM:
				s = fmt::format("@{:#x}", t.blocked_sync);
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

	auto detail_line(size_t pid, const vector<Proc::proc_info>& plist, int width) -> string {
		const auto* ext = get(pid);
		if (ext == nullptr or ext->threads.empty() or width < 10) return {};
		const auto& t = ext->threads.front();

		string line = "T" + std::to_string(t.tid) + ' ' + state_name(t.state);
		if (const string b = blocked_string(t, plist); not b.empty()) line += ' ' + b;
		line += " | cpu " + std::to_string(t.last_cpu) + " mask " + runmask_string(t);

		if (ext->channels_known) {
			unsigned snd = 0, rcv = 0, rep = 0;
			for (const auto& c : ext->channels) { snd += c.send_q; rcv += c.receive_q; rep += c.reply_q; }
			line += " | " + std::to_string(ext->channels.size()) + " chan";
			if (not ext->channels.empty()) line += fmt::format(" (snd {} rcv {} rep {})", snd, rcv, rep);
		}

		if (ext->threads.size() > 1) {
			std::map<string, int> counts;
			for (const auto& th : ext->threads) counts[state_name(th.state)]++;
			vector<std::pair<string, int>> sorted(counts.begin(), counts.end());
			std::ranges::stable_sort(sorted, [](const auto& a, const auto& b) { return a.second > b.second; });
			line += " | ";
			for (size_t i = 0; i < sorted.size(); i++)
				line += (i ? " " : "") + std::to_string(sorted[i].second) + 'x' + sorted[i].first;
		}
		return uresize(line, static_cast<size_t>(width));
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
		auto draw_threads(const vector<Proc::proc_info>& plist, int x, int y, int width, int height) -> string {
			string out;
			const int target = Config::getB("show_detailed") ? Config::getI("detailed_pid") : Proc::selected_pid;
			const int rows = height - 3;
			const string target_name = target > 0 ? pid_name(static_cast<size_t>(target), plist) : string{};

			out += clear_row(y + 1, x, width) + Theme::c("title") + Fx::b;
			const int name_w = std::clamp(width / 6, 10, 18);
			const int fixed = 6 + name_w + 1 + 10 + 8 + 4 + 6 + 7;
			const int blk_w = std::max(0, width - 2 - fixed);
			out += rjust("Tid:", 5) + ' ' + ljust("Name:", name_w) + ' ' + ljust("State:", 10) + rjust("Prio:", 7) + ' '
				+ rjust("CPU", 3) + ' ' + rjust("Mask", 5) + ' ' + rjust("Cpu%", 6) + ' '
				+ ljust(fmt::format("Blocked on [threads of {} {}]", target > 0 ? std::to_string(target) : "-", target_name), blk_w, true) + Fx::ub;

			const auto* ext = target > 0 ? get(static_cast<size_t>(target)) : nullptr;
			int row = 0;
			if (ext == nullptr) {
				out += clear_row(y + 2, x, width) + Theme::c("inactive_fg")
					+ "Select a process (arrows) or open it with Enter, then press T. Press T again to return.";
				row = 1;
			}
			else {
				for (const auto& t : ext->threads) {
					if (row >= rows - (ext->threads.size() > static_cast<size_t>(rows) ? 1 : 0)) break;
					const bool fifo = t.policy == SCHED_FIFO;
					out += clear_row(y + 2 + row, x, width) + Fx::reset
						+ Theme::c("main_fg") + rjust(std::to_string(t.tid), 5) + ' '
						+ ljust(thread_label(t), name_w, true) + ' '
						+ state_color(t.state) + ljust(state_name(t.state), 10)
						+ (fifo ? Theme::c("hi_fg") : Theme::c("main_fg")) + rjust(prio_string(t), 7) + ' '
						+ Theme::c("main_fg") + rjust(std::to_string(t.last_cpu), 3) + ' '
						+ rjust(runmask_string(t), 5) + ' '
						+ rjust(fmt::format("{:.1f}", t.cpu_p), 6) + ' '
						+ (is_ipc_blocked(t.state) ? Theme::c("hi_fg") : Theme::c("main_fg"))
						+ ljust(blocked_string(t, plist), blk_w, true);
					row++;
				}
				if (ext->threads.size() > static_cast<size_t>(row)) {
					out += clear_row(y + 2 + row, x, width) + Theme::c("inactive_fg")
						+ fmt::format("... {} more threads", ext->threads.size() - static_cast<size_t>(row));
					row++;
				}
			}
			for (; row < rows; row++) out += clear_row(y + 2 + row, x, width);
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
			const int lines_per_core = std::max(1, rows / ncpu);

			out += clear_row(y + 1, x, width) + Theme::c("title") + Fx::b
				+ ljust("Core  Load  Threads grouped by the CPU they last ran on (cpu% prio; * pinned here, ~ may migrate)  [C: back]", width - 2, true) + Fx::ub;

			//? Group every known thread by the CPU it last ran on
			vector<vector<core_item>> per_core(static_cast<size_t>(ncpu));
			for (const auto& [pid, ext] : procs) {
				for (const auto& t : ext.threads) {
					if (t.last_cpu >= ncpu) continue;
					if (t.cpu_p < 0.5 and t.state != STATE_RUNNING) continue;
					per_core[t.last_cpu].push_back({&t, pid});
				}
			}

			int row = 0;
			for (int c = 0; c < ncpu and row < rows; c++) {
				auto& items = per_core[static_cast<size_t>(c)];
				std::ranges::sort(items, [](const auto& a, const auto& b) { return a.t->cpu_p > b.t->cpu_p; });
				long long load = -1;
				if (static_cast<size_t>(c) < Cpu::current_cpu.core_percent.size() and not Cpu::current_cpu.core_percent[c].empty())
					load = Cpu::current_cpu.core_percent[c].back();

				const string head = rjust("C" + std::to_string(c), 4) + ' ' + rjust(load >= 0 ? std::to_string(load) + "%" : "-", 4) + "  ";
				const int item_w = std::max(10, width - 2 - 11);
				size_t idx = 0;
				for (int l = 0; l < lines_per_core and row < rows; l++, row++) {
					out += clear_row(y + 2 + row, x, width) + Fx::reset
						+ (l == 0 ? Theme::c("title") + Fx::b + head + Fx::ub : string(11, ' '));
					string line;
					int used = 0;
					if (items.empty() and l == 0) {
						out += Theme::c("inactive_fg") + "no thread above 0.5%";
						continue;
					}
					while (idx < items.size()) {
						const auto& it = items[idx];
						const bool pinned = it.t->runmask_known and it.t->runmask == (1u << c);
						const string pname = pid_name(it.pid, plist);
						string item = thread_label(*it.t) + '[' + (pname.empty() ? std::to_string(it.pid) : pname) + "] "
							+ fmt::format("{:.0f}%", it.t->cpu_p) + ' ' + prio_string(*it.t) + (pinned ? "*" : (single_core(*it.t) ? "" : "~")) + "  ";
						const int len = static_cast<int>(ulen(item));
						if (used + len > item_w and used > 0) break;
						const string& color = it.t->state == STATE_RUNNING ? Theme::c("proc_misc") : Theme::c("main_fg");
						line += color + uresize(item, static_cast<size_t>(item_w - used));
						used += len;
						idx++;
					}
					out += line;
				}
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
}

#endif // __QNX__
