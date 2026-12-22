root@OpenWrt:~# modinfo tcp_bbr3

name:           tcp_bbr3

filename:       (builtin)

license:        Dual BSD/GPL

• 运行以下命令确认结果：

sysctl net.ipv4.tcp_available_congestion_control

sysctl net.ipv4.tcp_congestion_control

sysctl net.core.default_qdisc

• 成功标志：

• tcp_available_congestion_control 中包含 bbr3（例如 reno cubic bbr3）。

• tcp_congestion_control 输出 bbr3。

• default_qdisc 输出 fq。

. 检查开机配置文件是否生效

cat /etc/sysctl.d/99-bbr3.conf

• 成功标志：能正常看到 net.core.default_qdisc=fq 和 net.ipv4.tcp_congestion_control=bbr3。
