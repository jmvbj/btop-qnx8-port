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

//* QNX-only runtime views for btop: per-thread state, IPC blocking target,
//* priority + scheduling policy, last CPU, runmask and channel queues.
//* All data comes from /proc/<pid>/ctl devctl() calls (sys/procfs.h, sys/debug.h).

#pragma once

#if defined(__QNX__)

#include <atomic>
#include <cstdint>
#include <string>
#include <string_view>
#include <unordered_map>
#include <vector>

#include "../btop_shared.hpp"

namespace QnxExt {

	//* One thread of a process, from DCMD_PROC_TIDSTATUS (+ DCMD_PROC_THREADCTL)
	struct thread_info {
		uint32_t tid{};
		std::string name;               // thread name, may be empty
		uint8_t state{};                // STATE_* from sys/states.h
		uint8_t priority{};             // current (possibly inherited) priority
		uint8_t real_priority{};        // base priority
		uint8_t policy{};               // SCHED_FIFO / SCHED_RR / SCHED_OTHER / SCHED_SPORADIC
		uint16_t last_cpu{};            // CPU the thread last ran on
		int32_t blocked_pid{-1};        // SEND/REPLY: server pid
		int32_t blocked_chid{-1};       // SEND/REPLY: server chid, RECEIVE: own chid
		uint64_t blocked_sync{};        // MUTEX/CONDVAR/SEM: sync object address
		uint32_t blocked_tid{};         // JOIN: target tid
		uint64_t nsec_since_block{};    // time spent blocked (ms resolution)
		uint64_t sutime{};              // system + user time in ns
		double cpu_p{};                 // percent of one CPU over the last interval
		uint32_t runmask{};             // CPUs 0..31 the thread may run on (0 = unknown)
		bool runmask_known{};
	};

	//* One channel of a process, from DCMD_PROC_CHANNELS
	struct channel_info {
		int chid{};
		unsigned send_q{}, receive_q{}, reply_q{}, pulse_q{};
	};

	struct proc_ext {
		std::vector<thread_info> threads;
		std::vector<channel_info> channels;
		bool channels_known{};
	};

	enum class View : int { Procs = 0, Threads = 1, Cores = 2 };

	//? Collection, called from Proc::collect() in the runner thread
	void begin_cycle(uint64_t time_now_ns);
	void collect_process(int ctl_fd, size_t pid);
	void end_cycle();

	//? Read-only access (runner thread)
	auto get(size_t pid) -> const proc_ext*;

	//? Formatting helpers
	auto state_name(uint8_t state) -> std::string;
	auto policy_char(uint8_t policy) -> char;
	auto prio_string(const thread_info& t) -> std::string;     // "40f" or "10f/40" (current/base)
	auto runmask_string(const thread_info& t) -> std::string;  // "all", "0x2" or "?"
	auto blocked_string(const thread_info& t, const std::vector<Proc::proc_info>& plist) -> std::string;

	//? Detail box helpers
	auto main_prio(size_t pid) -> std::string;
	//? Colored line of exactly `width` visible columns; segments that don't fit are dropped whole
	auto detail_line(size_t pid, const std::vector<Proc::proc_info>& plist, int width) -> std::string;

	//? --rt-safe: run btop below the default user priority (10) so it never preempts real-time threads.
	//? Must be called from the main thread before other threads are created; they inherit the priority.
	constexpr int rt_safe_priority = 5;
	auto apply_rt_safe(int priority) -> bool;
	auto rt_safe_badge() -> std::string;    // e.g. "QNX rt-safe 5r", empty if not applied

	//? Alternative proc box views, toggled with 'T' (threads) and 'C' (cores)
	extern std::atomic<int> view;
	void toggle_view(View v);
	auto draw_view(const std::vector<Proc::proc_info>& plist, int x, int y, int width, int height) -> std::string;

	//? Thread view selection: up/down/page_up/page_down/home/end move the highlighted thread.
	//? Called from the input thread; returns true if the key was handled.
	auto thread_select(std::string_view key) -> bool;

	//? "Threads" / "Cores" buttons on the proc box border, right-aligned to end at max_col.
	//? Returns an empty string (and removes the mouse mappings) when they don't fit after min_col.
	auto view_buttons(int row, int min_col, int max_col) -> std::string;
}

#endif // __QNX__
