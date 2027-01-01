
# ----------------v2raya选 设置-----------------

1---第一项选: 透明代理/系统代理: 启用分流规则与规则端口所选模式一致

# ---------------------------------------

2--方式选---tproxy--------

# ---------------------------------------

3----规则端口的分流模式-------选-------RoutingA设置------------- 
3.1----RoutingA 分流规则添加---->

default: direct
# write your own rules below
domain(domain:mail.qq.com)->direct

domain(geosite:category-scholar-!cn, geosite:category-scholar-cn)->direct
source(192.168.2.10/24) && domain(geosite:google-scholar)->proxy
source(192.168.2.10/24) && domain(geosite:geolocation-!cn, geosite:google)->proxy
domain(geosite:cn)->direct
source(192.168.2.10/24) && ip(geoip:hk,geoip:mo)->proxy
ip(geoip:private, geoip:cn)->direct
source(192.168.2.10/24)->proxy
