
global {

    wan_interface: auto
    lan_interface: br-lan
    # 日志级别可选值: error, warn, info, debug, trace
    log_level: info
    dial_mode: domain++
    auto_config_kernel_parameter: true
    data_dir: '/etc/honk/data'
    # Empty: log to stdout, which procd forwards to syslog/logread.
    log_file: ''
    tcp_check_url: 'https://www.gstatic.com/generate_204'
    tcp_check_http_method: HEAD
    check_interval: 300s
    bootstrap_resolver: '223.5.5.5:53'
    nfqueue_enable: true
}

# DNS 智能分流解析配置

dns {

    # 省略 bind，只保留透明 :53，避免额外暴露无认证的递归监听器。
    ipversion_prefer: 4
    use_host: true
    # 自动推断直连公网路径的 /24；代理上游不会携带生成的 ECS。
    client_subnet: auto
    upstream {
        # 固定 IP 避免 bootstrap 依赖；显式 direct 让国内 CDN 使用直连 ECS。
        alidns: 'https://223.5.5.5/dns-query?tls_server_name=dns.alidns.com' -> direct
        # 境外解析使用可代理的 DoH；DoQ/DoH3 也可经代理，但所选节点须支持 UDP。
        googledns: 'https://8.8.8.8/dns-query?tls_server_name=dns.google' -> proxy
    }
    routing {
        request {
            # 已知污染域名直接走代理，其余先取更接近直连出口的应答。
            # 若 geosite:private 在你的词条库中不存在，可改用 suffix: lan, suffix: local, suffix: home.arpa
            qname(geosite:private) -> alidns
            qname(geosite:cn, suffix: netease.com, suffix: 163.com) -> alidns
            fallback: googledns
        }
    }

}

# 代理节点与订阅源配置

node {

    # 【注意】请务必替换为完整的 vless:// 链接，否则程序无法启动
    node_static_a: 'vless://...'
}

# 策略组配置

group {

    proxy {
        filter: name('node_static_a')
        policy: fixed(0)
    }

}

routing {

    # 1. 系统网络与本地基础 DNS 进程无条件直连，防止死循环
    pname(NetworkManager, systemd-networkd, systemd-resolved, dnsmasq) -> direct(must)
    dip(224.0.0.0/3, 'ff00::/8') -> direct(must)

    # 2. 局域网直连（保留 53 端口给 DNS 接管）
    dip(geoip:private) && !dport(53) -> direct(must)

    # 3. DNS 上游分流
    dip(1.1.1.1, 8.8.8.8, 9.9.9.9, 149.112.112.112, 1.0.0.1) -> proxy
    domain(full:dns.google, suffix:cloudflare-dns.com, full:dns.quad9.net, suffix:opendns.com, full:one.one.one.one) -> proxy
    dip(223.5.5.5, 223.6.6.6, 119.29.29.29) -> direct

    # 4. Steam / Valve CDN 直连
    dip(45.121.184.0/24, 103.10.124.0/23, 103.28.54.0/24, 146.66.152.0/24, 146.66.155.0/24, 153.254.86.0/24, 155.133.224.0/22, 155.133.230.0/24, 155.133.232.0/23, 155.133.234.0/24, 155.133.236.0/22, 155.133.240.0/23, 155.133.244.0/23, 155.133.246.0/24, 155.133.248.0/21, 162.254.192.0/21, 185.25.182.0/23, 190.217.32.0/22, 192.69.96.0/22, 205.196.6.0/24, 208.64.200.0/22, 208.78.164.0/22, 205.185.194.0/24) -> direct

    # 5. 国内特定服务、IP 与域名直连 + BT
    domain(suffix:onetechcloud.com, suffix:weixin.com, suffix:wechat.com, suffix:qq.com) -> direct       
    domain(suffix:amap.com, suffix:autonavi.com, suffix:gaode.com) -> direct
    domain(geosite:category-ai-cn) -> direct
    dip(geoip:cn) -> direct
    domain(geosite:cn) -> direct
    dscp(0x4) -> direct

    # 6. 按需拦截 QUIC（如需保留国内 QUIC，可移至第 7 段之后）
    # l4proto(udp) && dport(443) -> block

    # 7. 仅允许指定设备的剩余海外流量走代理（确保该设备已关闭“随机 MAC”）
    # sip(192.168.x.x) -> proxy
    mac('11:1a:10:cd:34:11') -> proxy

    # 8. 兜底直连
    fallback: direct

}

experimental {

    clash_api {
        external_controller: '127.0.0.1:9090'
        default_mode: 'Rule'
    }
    native_api {
        enabled: false
        listen: '0.0.0.0:9527'
        password_auth: true
        config_write: true
        ui: 'embedded'
    }
    cache_file {
        enabled: true
    }

}
