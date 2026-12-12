#!/bin/sh
# Start the demo programs on the QNX target (as root). Usage: run_demo.sh start|stop|status
# The programs are in /data/demo/
D=/data/demo
case "${1:-start}" in
start)
	slay -f ipc_client ipc_server mc_burner >/dev/null 2>&1
	sleep 1
	$D/ipc_server > /tmp/ipc_server.log 2>&1 &
	sleep 1
	$D/ipc_client reply > /tmp/ipc_client_reply.log 2>&1 &
	$D/ipc_client send  > /tmp/ipc_client_send.log 2>&1 &
	$D/mc_burner > /tmp/mc_burner.log 2>&1 &
	sleep 2
	cat /tmp/ipc_server.log /tmp/ipc_client_reply.log /tmp/ipc_client_send.log /tmp/mc_burner.log
	;;
stop)
	slay -f ipc_client ipc_server mc_burner >/dev/null 2>&1
	echo stopped
	;;
status)
	# default columns: pid tid name prio STATE Blocked
	for p in ipc_server ipc_client mc_burner; do pidin -p $p; done
	echo "--- mc_burner thread runmasks ---"
	pidin -p mc_burner -f aibhJ
	;;
esac
