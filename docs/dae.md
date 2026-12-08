# ------------mosdns开启---------------

防止 DNS 泄漏

# 远程 DNS 服务器

8.8.8.8, 1.1.1.1, 9.9.9.9，选其它DNS在dae的routing下定义

# ------------dae--设置-------------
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
    
    dial_mode: "domain+"
    
    # 性能与兼容性优化（由 dae 自动处理内核与防火墙）
    
    auto_config_kernel_parameter: true
    so_mark_from_dae: 0

    allow_insecure: false
    tls_implementation: tls
    bandwidth_max_tx: '40 mbps'
    bandwidth_max_rx: '40 mbps'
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
    
    node_static_a: 'a'
    # node_static_b: 'b'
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
