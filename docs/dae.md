global {

    # 日志级别可选值: error, warn, info, debug, trace

    log_level: warn

    # 基础路由与接口配置
    
    tproxy_port: 12345
    lan_interface: "br-lan"
    wan_interface: "auto"

    pprof_port: 0
    tproxy_port_protect: true
    bpf_conn_state_map_size: 65536
    # 核心分流与解析策略
    
    dial_mode: "domain++"
    bootstrap_resolver: '223.5.5.5:53'
    # 性能与兼容性优化（由 dae 自动处理内核与防火墙）
    
    auto_config_kernel_parameter: true
    so_mark_from_dae: 0

    allow_insecure: false
    tls_implementation: tls
    #bandwidth_max_tx: '40 mbps'
    #bandwidth_max_rx: '40 mbps'
    
}

# DNS 智能分流解析配置
dns {

    ipversion_prefer: 4

    upstream {
        # 固定 IP 避免 bootstrap 依赖；显式 direct 让国内 CDN 使用直连 ECS。
        alidns: 'https://223.5.5.5/dns-query?tls_server_name=dns.alidns.com'
        googledns: 'https://1.1.1.1/dns-query?tls_server_name=one.one.one.one'
        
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
    node_static_a: 'vless://.....'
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
    domain(full:dns.google, suffix:cloudflare-dns.com, full:dns.quad9.net, suffix:opendns.com, full:one.one.one.one) -> proxy
    #sip(192.168.2.x) && domain(geosite:google) -> proxy
    mac('1e:cz:67:dd:44:11') && domain(geosite:google) -> proxy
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
    #sip(192.168.2.x) && l4proto(udp) && dport(443) -> block
    mac('1e:cz:67:dd:44:11') && l4proto(udp) && dport(443) -> block

    # 7. 仅允许指定设备的剩余海外流量走代理（确保该设备已关闭“随机 MAC”）
    #sip(192.168.2.x) -> proxy
    mac('1e:cz:67:dd:44:11') -> proxy

    # 8. 兜底直连
    fallback: direct
}
