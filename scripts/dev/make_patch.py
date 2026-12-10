#!/usr/bin/env python3
"""按"锚点文本 + 插入/替换"规则生成增量补丁，保证可重复生成、锚点不匹配时立即失败。

用法：make_patch.py <补丁编号>     例如 make_patch.py 0002
流程：在开发工作区检出官方基线 -> 应用编号更小的补丁并提交 -> 执行该编号的编辑规则 -> git diff 导出到 patches/
"""
import pathlib
import subprocess
import sys

REPO_ROOT = pathlib.Path(__file__).resolve().parents[2]
BASE_REPO = "https://github.com/qnx-ports/btop.git"
BASE_COMMIT = "6aaf30bcdb6b7f0e156758bbdc40df9b11ab3a3e"
DEV = REPO_ROOT / "build_work" / "patchdev"

QNX_IF = "#if defined(__QNX__)\n"
QNX_ENDIF = "#endif\n"


def git(*args, check=True):
    return subprocess.run(["git", "-C", str(DEV), *args], check=check, capture_output=True, text=True)


def edit(path, old, new, count=1):
    """把 old 替换为 new；old 必须恰好出现 count 次。"""
    p = DEV / path
    s = p.read_text(encoding="utf-8")
    n = s.count(old)
    if n != count:
        raise SystemExit(f"[ERROR] {path}: 锚点出现 {n} 次（期望 {count}）:\n{old}")
    p.write_text(s.replace(old, new), encoding="utf-8")


def insert_after(path, anchor, text):
    edit(path, anchor, anchor + text)


def insert_before(path, anchor, text):
    edit(path, anchor, text + anchor)


# ---------------------------------------------------------------------------- 0002
def patch_0002():
    """修复官方 QNX 后端的三个问题（只改 src/qnx/btop_collect.cpp）：
    B3 状态表缺 STATE_SEND_NOTIFY、STATE_TIMEOUT_MAX 与 STATE_CREATE 键冲突，且用 .at() 查表，未知状态会抛异常；
    B4 cpu_s 被赋值为纳秒，而详情框按秒计算运行时长，导致 Elapsed 显示为乱数；
    B5 open("/proc/<pid>/ctl") 失败时未检查返回值。
    """
    c = "src/qnx/btop_collect.cpp"
    # B5
    insert_after(c, "int ctl_fd = open(ctl_path.c_str(), O_RDONLY);\n",
        "\t\t\t\tif (ctl_fd == -1) continue;  // process exited meanwhile or no permission\n")
    # B3：STATE_TIMEOUT_MAX 只是编码上限（与 STATE_CREATE 同值 24），不是线程状态
    edit(c, "\t\t{ STATE_TIMEOUT_MAX,\t'T' },  \n", "")
    insert_after(c, "\t\t{ STATE_TIMER_DELEGATE,\t'd' },  // d for delegate\n",
        "\t\t{ STATE_SEND_NOTIFY,\t'N' },  // N for notify\n")
    insert_after(c, '\t\t{ \'d\', "TimerDelegate" },\n', '\t\t{ \'N\', "SendNotify" },\n')
    edit(c, "\t\t\t\t\tnew_proc.state = qnx_proc_states.at(procstatus.state);\n",
        "\t\t\t\t\tconst auto state_it = qnx_proc_states.find(procstatus.state);\n"
        "\t\t\t\t\tnew_proc.state = (state_it != qnx_proc_states.end()) ? state_it->second : 'U';\n")
    edit(c, "\t\tdetailed.status = qnx_detailed_proc_states.at(detailed.entry.state);\n",
        "\t\tconst auto status_it = qnx_detailed_proc_states.find(detailed.entry.state);\n"
        "\t\tdetailed.status = (status_it != qnx_detailed_proc_states.end()) ? status_it->second : \"Unknown\";\n")
    # B4：start_time 为纳秒；cpu_s 与其他平台一致改为秒，cpu_c 直接使用纳秒的 start_time 保持原公式
    edit(c, "\t\t\t\tnew_proc.cpu_s = info.start_time;\n",
        "\t\t\t\tnew_proc.cpu_s = info.start_time / 1'000'000'000ull;  // seconds, as used for Elapsed\n")
    edit(c, "/ max(1.0, (double)time_now_ns - new_proc.cpu_s);\n",
        "/ max(1.0, (double)time_now_ns - (double)info.start_time);\n")


# ---------------------------------------------------------------------------- 0003
def patch_0003():
    """QNX 运行时视图钩子：线程/IPC/多核采集，详情框 QNX 信息行，T/C 视图切换。"""
    # 1) btop_collect.cpp（QNX 专用文件，不需要宏保护）
    c = "src/qnx/btop_collect.cpp"
    insert_after(c, '#include "../btop_tools.hpp"\n', '#include "btop_qnx_ext.hpp"\n')
    insert_after(c,
        "\t\t\tgettimeofday(&currentTime, nullptr);\n"
        "\t\t\tconst uint64_t time_now_ns = (currentTime.tv_sec * 1e6 + currentTime.tv_usec) * 1e3;\n",
        "\t\t\tQnxExt::begin_cycle(time_now_ns);\n")
    insert_before(c, "                new_proc.p_nice = info.priority;\n",
        "\t\t\t\t//? Per-thread state, IPC target, priority/policy, last cpu, runmask and channels\n"
        "\t\t\t\tQnxExt::collect_process(ctl_fd, pid);\n\n")
    insert_before(c, "\t\t\t//? Update the details info box for process if active\n",
        "\t\t\tQnxExt::end_cycle();\n\n")

    # 2) btop_draw.cpp
    d = "src/btop_draw.cpp"
    insert_after(d, '#include "btop_draw.hpp"\n',
        QNX_IF + '#include "qnx/btop_qnx_ext.hpp"\n' + QNX_ENDIF)
    edit(d, '\t\t\t\tif (item_fit >= 8) out += cjust("Nice:", item_width);\n',
        QNX_IF + '\t\t\t\tif (item_fit >= 8) out += cjust("Prio:", item_width);\n'
        "#else\n" + '\t\t\t\tif (item_fit >= 8) out += cjust("Nice:", item_width);\n' + QNX_ENDIF)
    edit(d, "\t\t\tif (item_fit >= 8) out += cjust(to_string(detailed.entry.p_nice), item_width);\n",
        QNX_IF + "\t\t\tif (item_fit >= 8) out += cjust(QnxExt::main_prio(detailed.entry.pid), item_width);\n"
        "#else\n" + "\t\t\tif (item_fit >= 8) out += cjust(to_string(detailed.entry.p_nice), item_width);\n" + QNX_ENDIF)
    insert_after(d, '\t\t\t\t+ Theme::c("title") + Fx::b + detailed.memory;\n',
        QNX_IF
        + "\t\t\t//? QNX: main thread state, IPC blocking target, cpu/runmask, channels and thread states\n"
        + "\t\t\tout += Mv::to(d_y + 3, d_x + 1) + Fx::ub + QnxExt::detail_line(detailed.entry.pid, plist, d_width - 2);\n"
        + QNX_ENDIF)
    insert_after(d, "\t\t\tconst int sort_pos = x + width - sort_len - 8;\n",
        QNX_IF
        + "\t\t\t//? QNX: Threads / Cores view buttons between the filter and the per-core button, when there is room\n"
        + "\t\t\t{\n"
        + "\t\t\t\tconst int filter_end = x + 9 + 3 + (filter_text.empty() ? 5 : 1 + (int)ulen(filter_text))\n"
        + "\t\t\t\t\t+ (not filtering and not filter_text.empty() ? 4 : 0) + (filtering ? 2 : 0);\n"
        + "\t\t\t\tconst int right_end = (width > 55 + sort_len ? sort_pos - 25 : (width > 45 + sort_len ? sort_pos - 15 : sort_pos - 6));\n"
        + "\t\t\t\tout += QnxExt::view_buttons(y, filter_end + 1, right_end - 1);\n"
        + "\t\t\t}\n"
        + QNX_ENDIF)
    insert_after(d, "\t\twhile (lc++ < height - 3) out += Mv::to(y+lc+1, x+1) + string(width - 2, ' ');\n",
        QNX_IF
        + "\t\t//? QNX: thread view (T) or per-core view (C) replaces the process rows\n"
        + "\t\tif (QnxExt::view.load() != 0) out += QnxExt::draw_view(plist, x, y, width, height);\n"
        + QNX_ENDIF)

    # 3) btop_input.cpp
    i = "src/btop_input.cpp"
    insert_after(i, '#include "btop_input.hpp"\n',
        QNX_IF + '#include "qnx/btop_qnx_ext.hpp"\n' + QNX_ENDIF)
    # 线程视图打开时，方向键/翻页键在线程列表中移动（必须排在进程列表的方向键处理之前）
    insert_before(i,
        "\t\t\t\telse if (is_in(key, \"up\", \"down\", \"page_up\", \"page_down\", \"home\", \"end\") or (vim_keys and is_in(key, \"j\", \"k\", \"g\", \"G\"))) {\n",
        QNX_IF
        + "\t\t\t\telse if (QnxExt::thread_select(key)) {\n\t\t\t\t\tredraw = false;\n\t\t\t\t}\n"
        + QNX_ENDIF)
    insert_before(i,
        "\t\t\t\telse keep_going = true;\n\n\t\t\t\tif (not keep_going) {\n\t\t\t\t\tRunner::run(\"proc\", no_update, redraw);",
        QNX_IF
        + '\t\t\t\telse if (key == "T")\n\t\t\t\t\tQnxExt::toggle_view(QnxExt::View::Threads);\n'
        + '\t\t\t\telse if (key == "C")\n\t\t\t\t\tQnxExt::toggle_view(QnxExt::View::Cores);\n'
        + QNX_ENDIF)


def patch_0004():
    """在磁盘面板首位显示 /dev/shmem：statvfs() 对其返回 0，改用 /proc/vm/stats 的 cache_shmem（实测随对象写入精确变化）。"""
    c = "src/qnx/btop_collect.cpp"
    insert_after(c, "\tuint64_t totalRam = 0;\n",
        "\tuint64_t shmem_bytes = 0;  // cache_shmem from /proc/vm/stats\n")
    edit(c,
        "\t\t\t\t} else if (label == \"cache_shmem\") {\n\t\t\t\t\tcacheRam += value;\n",
        "\t\t\t\t} else if (label == \"cache_shmem\") {\n\t\t\t\t\tcacheRam += value;\n\t\t\t\t\tshmem_bytes = value;\n")
    insert_after(c,
        "\t\t\tfor (const auto &mp : last_found)\n\t\t\t\tif (mp != \"/\")\n\t\t\t\tmem.disks_order.push_back(mp);\n",
        "\n"
        "\t\t\t//? POSIX shared memory objects live in RAM under /dev/shmem. statvfs() reports 0 for it,\n"
        "\t\t\t//? so show the kernel's cache_shmem counter against total RAM as the first disk entry.\n"
        "\t\t\tconst bool shm_filtered = not filter.empty() and (filter_exclude == v_contains(filter, \"/dev/shmem\"s));\n"
        "\t\t\tif (totalRam > 0 and not shm_filtered) {\n"
        "\t\t\t\tauto &shm = disks[\"/dev/shmem\"];\n"
        "\t\t\t\tif (shm.name.empty()) {\n"
        "\t\t\t\t\tshm.name = \"shmem\";\n"
        "\t\t\t\t\tshm.dev = \"/dev/shmem\";\n"
        "\t\t\t\t\tshm.fstype = \"shmem\";\n"
        "\t\t\t\t}\n"
        "\t\t\t\tshm.total = (int64_t)totalRam;\n"
        "\t\t\t\tshm.used = (int64_t)min(shmem_bytes, totalRam);\n"
        "\t\t\t\tshm.free = shm.total - shm.used;\n"
        "\t\t\t\tshm.used_percent = (int)round(((double)shm.used * 100.0) / shm.total);\n"
        "\t\t\t\tshm.free_percent = 100 - shm.used_percent;\n"
        "\t\t\t\tmem.disks_order.insert(mem.disks_order.begin(), \"/dev/shmem\");\n"
        "\t\t\t}\n")


def patch_0005():
    """--rt-safe（仅 QNX）：在创建采集线程前把主线程降到优先级 5，CPU 框底边显示回读的实际优先级；帮助菜单加入 T/C/--rt-safe。"""
    # 命令行
    insert_after("src/btop_cli.hpp", "\t\tstd::optional<std::uint32_t> updates;\n",
        QNX_IF + "\t\t// Run btop at a low priority so it never preempts real-time threads\n"
        "\t\tbool rt_safe {};\n" + QNX_ENDIF)
    insert_after("src/btop_cli.cpp",
        "\t\t\tif (arg == \"--force-utf\") {\n\t\t\t\tcli.force_utf = true;\n\t\t\t\tcontinue;\n\t\t\t}\n",
        QNX_IF + "\t\t\tif (arg == \"--rt-safe\") {\n\t\t\t\tcli.rt_safe = true;\n\t\t\t\tcontinue;\n\t\t\t}\n" + QNX_ENDIF)
    insert_after("src/btop_cli.cpp",
        "\t\t\t\"  {2}    --force-utf{1}         Override automatic UTF locale detection\\n\"\n",
        QNX_IF + "\t\t\t\"  {2}    --rt-safe{1}           QNX: run at priority 5 so btop never preempts real-time threads\\n\"\n" + QNX_ENDIF)

    # 主程序：在创建 runner 线程之前降低主线程优先级，runner 继承之
    b = "src/btop.cpp"
    insert_after(b, '#include "btop_menu.hpp"\n', QNX_IF + '#include "qnx/btop_qnx_ext.hpp"\n' + QNX_ENDIF)
    insert_after(b, "\tpthread_sigmask(SIG_BLOCK, &mask, &Input::signal_mask);\n",
        QNX_IF + "\t//? --rt-safe: lower the main thread before the runner thread is created, so it inherits the priority\n"
        "\tif (cli.rt_safe) QnxExt::apply_rt_safe(QnxExt::rt_safe_priority);\n" + QNX_ENDIF)

    # CPU 框底边徽章
    d = "src/btop_draw.cpp"
    insert_after(d, '\t\t\tInput::mouse_mappings["p"] = {button_y, x + 17, 1, 8};\n',
        QNX_IF
        + "\t\t\t//? QNX --rt-safe badge on the opposite border of the buttons\n"
        + "\t\t\tif (const string badge = QnxExt::rt_safe_badge(); not badge.empty())\n"
        + "\t\t\t\tout += Mv::to(cpu_bottom ? y : y + height - 1, x + 2) + Theme::c(\"cpu_box\") + Symbols::title_left_down\n"
        + "\t\t\t\t\t+ Fx::b + Theme::c(\"hi_fg\") + badge + Fx::ub + Theme::c(\"cpu_box\") + Symbols::title_right_down;\n"
        + QNX_ENDIF)

    # 帮助菜单
    insert_after("src/btop_menu.cpp", '\t\t{"e", "Toggle processes tree view."},\n',
        QNX_IF
        + '\t\t{"T", "QNX: threads of the selected process (state, IPC target, prio, cpu, runmask)."},\n'
        + '\t\t{"C", "QNX: threads grouped by the CPU they last ran on."},\n'
        + QNX_ENDIF)


def patch_0006():
    """给 btop 自己的线程命名（btop_main / btop_runner），在 QNX 的 pidin 与线程视图中可辨认。"""
    insert_after("src/btop.cpp", "\telse {\n\t\tGlobal::_runner_started = true;\n\t}\n",
        QNX_IF
        + "\t//? Name btop's own threads so they can be told apart in pidin and in the thread view\n"
        + "\tpthread_setname_np(pthread_self(), \"btop_main\");\n"
        + "\tpthread_setname_np(Runner::runner_id, \"btop_runner\");\n"
        + QNX_ENDIF)


PATCHES = {
    "0002": ("qnx-fix-proc-state-elapsed", patch_0002),
    "0003": ("qnx-runtime-views", patch_0003),
    "0004": ("qnx-shmem-disk", patch_0004),
    "0005": ("qnx-rt-safe", patch_0005),
    "0006": ("qnx-thread-names", patch_0006),
}


def main():
    if len(sys.argv) != 2 or sys.argv[1] not in PATCHES:
        raise SystemExit(f"用法: {sys.argv[0]} <{'|'.join(PATCHES)}>")
    num = sys.argv[1]
    name, fn = PATCHES[num]

    if not (DEV / ".git").exists():
        DEV.parent.mkdir(parents=True, exist_ok=True)
        subprocess.run(["git", "clone", "-q", "--filter=blob:none", "--no-checkout", BASE_REPO, str(DEV)], check=True)
    git("fetch", "-q", "origin", BASE_COMMIT, check=False)
    git("checkout", "-q", "-f", "--detach", BASE_COMMIT)
    git("clean", "-q", "-fdx")

    # 应用编号更小的补丁并提交，作为本补丁的基准
    for p in sorted((REPO_ROOT / "patches").glob("*.patch")):
        if p.name.split("-")[0] >= num:
            continue
        git("apply", str(p))
        print(f"[INFO] 基准已应用 {p.name}")
    git("-c", "user.name=patchdev", "-c", "user.email=patchdev@localhost", "commit", "-q", "-a", "-m", "base", "--allow-empty")

    fn()
    diff = git("diff").stdout
    if not diff:
        raise SystemExit("[ERROR] 编辑后没有差异")
    for old in (REPO_ROOT / "patches").glob(f"{num}-*.patch"):
        old.unlink()
    out = REPO_ROOT / "patches" / f"{num}-{name}.patch"
    out.write_text(diff, encoding="utf-8", newline="\n")
    print(f"[OK] 已生成 {out.relative_to(REPO_ROOT)}（{diff.count(chr(10))} 行）")


if __name__ == "__main__":
    main()
