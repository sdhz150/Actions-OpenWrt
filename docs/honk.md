global {

    wan_interface: auto
    lan_interface: br-lan
    # 日志级别可选值: error, warn, info, debug, trace
    log_level: info
    dial_mode: domain+
    auto_config_kernel_parameter: true
    data_dir: '/etc/honk/data'
    # Empty: log to stdout, which procd forwards to syslog/logread.
    log_file: ''
    tcp_check_url: 'https://www.gstatic.com/generate_204'
    tcp_check_http_method: HEAD
    check_interval: 300s
    bootstrap_resolver: '1.1.1.1:53'
    # Hold ambiguous LAN UDP first packets through NFQUEUE. Requires the
    # nfnetlink_queue and nft_queue kernel modules, which the package depends on.
    nfqueue_enable: true

}

# DNS 智能分流解析配置

dns {

    upstream {
    
        mosdns: 'udp://127.0.0.1:5335'
        
    }
    routing {
      request {
        fallback: mosdns
      }
   }
}

# 代理节点与订阅源配置

node {

    # 手动填写静态单个
    
    node_static_a: 'a://'
    # node_static_b: 'b://'
}

# 策略组配置

group {

    proxy {

        # 对多开启

        # policy: min_moving_avg

        # 对于单，直接使用 fixed 策略

        filter: name('node_static_a')
        policy: fixed(0)
        
        
    }
    
}

routing {

    # 1. 系统网络与本地基础 DNS 进程无条件直连，防止死循环
    pname(NetworkManager, systemd-resolved, dnsmasq) -> direct(must)
    dip(224.0.0.0/3, 'ff00::/8') -> direct(must)

    # 2. 放行 mosdns 进程进入下方规则匹配
    pname(mosdns) -> must_rules

    # 3. 【极简核心】mosdns 的海外 DoT 上游走代理，国内上游直连
    dip(1.1.1.1, 8.8.8.8, 9.9.9.9, 149.112.112.112) -> proxy(must)
    domain(full: dns.google, full: cloudflare-dns.com, full: dns.quad9.net, full: doh.opendns.com) -> proxy(must)

    dip(223.5.5.5, 223.6.6.6, 119.29.29.29) -> direct(must)
    domain(suffix:weixin.com, suffix:wechat.com, suffix:qq.com ) -> direct(must)
    # 4. 广告拦截
    # domain(geosite:category-ads-all) -> block

    ## 国内AI类应用
    domain(geosite:category-ai-cn)  -> direct
    # 5. 国内 IP 与国内域名直连
    dip(geoip:private, geoip:cn) -> direct
    domain(geosite:cn) -> direct

    # DSCP rule (match DSCP; is useful for BT bypass)
    dscp(0x4) -> direct
    
    # 6. 仅允许指定设备的剩余海外流量走代理
    # sip(192.168.2.224) && !dip(geoip:cn) && !dip(geoip:private) && !domain(geosite:cn)-> proxy

    mac('1e:cz:67:dd:44:11') && !dip(geoip:cn) && !dip(geoip:private) && !domain(geosite:cn)-> proxy
    # ==================== 4. 兜底策略 ====================
    
    # 其他所有设备、所有未命中的剩余流量全部强制直连
    
    fallback: direct
}
experimental {
    # Clash-compatible API (optional; served on loopback only). The embedded
    # doona UI uses the native API below.
    clash_api {
        external_controller: '127.0.0.1:9090'
        default_mode: 'Rule'
    }
    native_api {
        enabled: true
        listen: '0.0.0.0:9527'
        password_auth: true
        config_write: true
        ui: 'embedded'
        # ui: 'embedded-lite'   # doona lite, honk v0.1.0-beta.4 and later
    }
    cache_file {
        enabled: true
    }
}
