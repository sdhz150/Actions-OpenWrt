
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
    pname(dnsmasq, systemd-resolved) -> direct(must)
    dip(224.0.0.0/3, 'ff00::/8') -> direct(must)

    # 2. 强制局域网互访及访问路由器本机走直连（排除 53 端口，保留 dae/honk 对私网 DNS 的接管）
    dip(geoip:private) && !dport(53) -> direct(must)
    dip(geoip:private) -> direct

    # 3. 海外 DNS 上游走代理，国内上游直连
    dip(1.1.1.1, 8.8.8.8, 9.9.9.9, 149.112.112.112, 1.0.0.1) -> proxy
    domain(full: dns.google, suffix: cloudflare-dns.com, full: dns.quad9.net, suffix: opendns.com) -> proxy
    #sip(192.168.x.x) && domain(geosite:google) -> proxy
    mac('11:1a:10:cd:34:11') && domain(geosite:google) -> proxy
    dip(223.5.5.5, 223.6.6.6, 119.29.29.29) -> direct

    # 4. 广告拦截
    domain(geosite:category-ads-all) -> block

    # 5. 国内特定服务、国内 IP 与国内域名直连
    domain(suffix: weixin.com, suffix: wechat.com, suffix: qq.com) -> direct
    domain(suffix: amap.com, suffix: autonavi.com, suffix: gaode.com) -> direct
    domain(geosite:category-ai-cn) -> direct
    dip(geoip:cn) -> direct
    domain(geosite:cn) -> direct

    # BT 流量直连
    dscp(0x4) -> direct

    # 6. 阻断代理设备的海外 QUIC (UDP 443)，防止断流
    # sip(192.168.x.x) && l4proto(udp) && dport(443) -> block
    mac('11:1a:10:cd:34:11') && l4proto(udp) && dport(443) -> block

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
