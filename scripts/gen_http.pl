#!/usr/bin/env perl
# 把 protocol/ 下的契约渲染成一份 .http 请求集：
#   .api   -> REST 请求（POST {{host}}/xxx）
#   .proto -> gRPC 请求（GRPC {{rpcHost}}/package.Service/Method）
#
# 用法：
#   perl scripts/gen_http.pl --out admin.http protocol/admin/v1/admin.api protocol/admin/admin.proto
#   perl scripts/gen_http.pl --outdir docs protocol/admin/v1/admin.api protocol/admin/admin.proto
#   perl scripts/gen_http.pl --merge --out admin.http ...   # 文件在就只补缺，不动已有内容
#
# 只依赖 core perl（macOS 自带 5.30），不装模块。选 perl 不选 sed/awk：
# 要按 @server 块取 prefix/jwt、按 message 递归拼 JSON，awk 写这个没法维护。
#
# .api 的约定：
#   - @server ( ... ) 里的 prefix / jwt 继承到该块每条路由
#   - 路由行：<method> <path> [ (ReqType) ] [ returns (RespType) ]
#   - @handler 上方的 // 注释当标题
#   - ReqType 全部字段都带 path:"xxx" 时视为无 body（只走路径参数）
#   - 被 // 整行注释掉的 service 块跳过
#
# .proto 的约定：
#   - rpc Method(Req) returns (Resp); 的 Req 决定请求体
#   - proto3 标量给占位值，repeated -> []，map<> -> {}，嵌套 message 展开到 3 层
#   - google.protobuf.Empty 不出 body，Timestamp 当字符串

use strict;
use warnings;
use File::Basename qw(dirname);
use File::Path qw(make_path);

my (@inputs, $out, $outdir, $merge);
while (@ARGV) {
    my $a = shift @ARGV;
    if    ($a eq '--out')    { $out    = shift @ARGV }
    elsif ($a eq '--outdir') { $outdir = shift @ARGV }
    elsif ($a eq '--merge')  { $merge  = 1 }
    elsif ($a =~ /^--/)      { die "未知参数：$a\n" }
    else                     { push @inputs, $a }
}
die "用法：$0 [--out FILE] [--outdir DIR] [--merge] <api|proto 文件...>\n" unless @inputs;

# --outdir 的文件名按模块推导：protocol/<模块>/... -> <模块>.http。
# 只给 --outdir 却能落在对的模块名下，多契约也不会互相覆盖。
sub default_name {
    my ($file) = @_;
    if ($file =~ m{^(?:\./)?protocol/([^/]+)/}) { return "$1.http" }
    (my $base = $file) =~ s{.*/}{};
    $base =~ s/\.(api|proto)$//i;
    return "$base.http";
}
$out = "$outdir/" . default_name($inputs[0]) if !$out && defined $outdir;
die "必须给 --out 或 --outdir\n" unless $out;
if (dirname($out) ne '.' && !-d dirname($out)) {
    make_path(dirname($out));
}

my (%api_types, %proto_types, %proto_enums);
my (@rest, @grpc);

# =============================================================================
# .api
# =============================================================================
sub parse_api {
    my ($file) = @_;
    open my $fh, '<', $file or die "打不开 $file: $!\n";
    my @lines = <$fh>;
    close $fh;

    # 类型表
    {
        my ($in, $cur) = (0, undef);
        for my $line (@lines) {
            my $l = $line;
            $l =~ s/\r?\n\z//;
            if (!$in) {
                $in = 1 if $l =~ /^type\s*\(/;
                next;
            }
            if ($l =~ /^\)/) { $in = 0; $cur = undef; next }
            if ($l =~ /^\s*([A-Za-z_]\w*)\s*\{\s*$/) { $cur = $1; $api_types{$cur} = []; next }
            if ($l =~ /^\s*\}\s*$/) { $cur = undef; next }
            next unless defined $cur;
            if ($l =~ /^\s*([A-Za-z_]\w*)\s+(\S+)\s*(?:`([^`]*)`)?\s*$/) {
                push @{ $api_types{$cur} }, [$1, $2, defined $3 ? $3 : ''];
            }
        }
    }

    # 路由
    my ($in_server, $in_svc) = (0, 0);
    my (%srv, $comment, $handler);
    for my $line (@lines) {
        my $l = $line;
        $l =~ s/\r?\n\z//;

        if ($l =~ m{^\s*//\s*(.*)$}) {
            my $text = $1;
            $text =~ s/\s+$//;
            $comment = $text if !defined $comment && $text ne "" && $text !~ /^perm:/;
            next;
        }
        if ($l =~ /^\@server\s*\(/) { $in_server = 1; %srv = (); $comment = undef; next }
        if ($in_server) {
            $srv{$1} = $2 if $l =~ /^\s*([A-Za-z_]\w*)\s*:\s*(.+?)\s*$/;
            $in_server = 0 if $l =~ /^\s*\)\s*$/;
            next;
        }
        if ($l =~ /^service\s+([A-Za-z_][\w-]*)\s*\{/) { $in_svc = 1; $comment = undef; next }
        if ($in_svc && $l =~ /^}/) { $in_svc = 0; $comment = undef; $handler = undef; next }
        next unless $in_svc;

        if ($l =~ /^\s*\@handler\s+([A-Za-z_]\w*)/) { $handler = $1; next }
        if ($l =~ /^\s*(get|post|put|delete|patch|head|options)\s+(\/\S*)(.*)$/i) {
            my ($method, $path, $rest) = (uc $1, $2, $3);
            # returns 之后的括号是响应类型，只在 returns 之前找 (Req)
            my ($before_returns) = split /\breturns\b/, $rest, 2;
            my ($req) = $before_returns =~ /\(([^)]*)\)/;
            push @rest, {
                method => $method,
                path   => $path,
                req    => $req,
                title  => defined $comment ? $comment : (defined $handler ? $handler : ''),
                prefix => defined $srv{prefix} ? $srv{prefix} : '',
                jwt    => defined $srv{jwt} ? $srv{jwt} : '',
            };
            ($comment, $handler) = (undef, undef);
        }
    }
}

# =============================================================================
# .proto
# =============================================================================
# 一行里可能有多个字段（单行 message），按 ; 逐个收。
# repeated 记在类型前缀上（渲染成 []），optional 当普通字段，map<> 渲染成 {}。
sub add_field {
    my ($msg, $line) = @_;
    while ($line =~ /(?:^|;)\s*(repeated\s+|optional\s+)?([\w.<>, ]+?)\s+([A-Za-z_]\w*)\s*=\s*\d+/g) {
        my ($mod, $type, $name) = ($1 // '', $2, $3);
        $type =~ s/\s+$//;
        $type = 'repeated ' . $type if $mod =~ /repeated/;
        push @{ $proto_types{$msg} }, [$name, $type];
    }
}

sub parse_proto {
    my ($file) = @_;
    open my $fh, '<', $file or die "打不开 $file: $!\n";
    my @lines = <$fh>;
    close $fh;

    my $pkg = '';
    for my $line (@lines) {
        if ($line =~ /^\s*package\s+([\w.]+)\s*;/) { $pkg = $1; last }
    }

    my ($msg, $svc) = (undef, undef);
    my $comment;
    for my $line (@lines) {
        my $l = $line;
        $l =~ s/\r?\n\z//;
        next if $l =~ /^\s*$/;

        if ($l =~ m{^\s*//\s*(.*)$}) {
            my $text = $1;
            $text =~ s/\s+$//;
            $comment = $text if !defined $comment && $text ne "";
            next;
        }
        $l =~ s{\s*//.*$}{};    # 行尾注释

        if ($l =~ /^\s*message\s+([A-Za-z_]\w*)\s*\{(.*)$/) {
            $msg = $1;
            $proto_types{$msg} = [];
            $comment = undef;
            my $rest = $2;
            # 单行 message（message Sub { string a = 1; }）也要收字段，
            # 否则 nested 字段渲染成 {}，看着像"这个字段没内容"。
            add_field($msg, $rest);
            $msg = undef if $rest =~ /\}/;
            next;
        }
        if ($l =~ /^\s*enum\s+([A-Za-z_]\w*)\s*\{/) {
            $proto_enums{$1} = 1;
            $msg = undef;
            $comment = undef;
            next;
        }
        if (defined $msg) {
            if ($l =~ /^\s*\}\s*$/) { $msg = undef; next }
            add_field($msg, $l);
            next;
        }
        if ($l =~ /^\s*service\s+([A-Za-z_]\w*)\s*\{/) { $svc = $1; $comment = undef; next }
        if (defined $svc && $l =~ /^\s*\}\s*$/) { $svc = undef; next }
        if (defined $svc
            && $l =~ /^\s*rpc\s+([A-Za-z_]\w*)\s*\(\s*([\w.]+)\s*\)\s*returns\s*\(\s*([\w.]+)\s*\)/) {
            push @grpc, {
                pkg     => $pkg,
                service => $svc,
                method  => $1,
                req     => $2,
                resp    => $3,
                title   => defined $comment ? $comment : $1,
            };
            $comment = undef;
        }
    }
}

for my $f (@inputs) {
    if    ($f =~ /\.api$/i)   { parse_api($f) }
    elsif ($f =~ /\.proto$/i) { parse_proto($f) }
    else                      { warn "跳过不认识的文件：$f\n" }
}

# =============================================================================
# 渲染
# =============================================================================
my %NUM = map { $_ => 1 } qw(int int8 int16 int32 int64 uint uint8 uint16 uint32 uint64
    float32 float64 sint32 sint64 fixed32 fixed64 sfixed32 sfixed64 double float);

sub placeholder {
    my ($type, $depth, $ind, $types, $enums) = @_;
    $type = '' unless defined $type;

    return '[]' if $type =~ /^repeated\s+/;
    return '{}' if $type =~ /^map\s*</;

    return 0       if $NUM{$type};
    return 'false' if $type eq 'bool';
    return '""'    if $type eq 'string' || $type eq 'bytes';
    return '""'    if $type eq 'google.protobuf.Timestamp';
    return '{}'    if $type eq 'google.protobuf.Empty';
    return 0       if $enums->{$type};

    if (my $fields = $types->{$type}) {
        return '{}' if $depth <= 0 || !@$fields;
        my @inner;
        for my $f (@$fields) {
            my ($name, $ftype, $tag) = @$f;
            my $key = $name;
            if (defined $tag && $tag =~ /json:"([^",]+)/) { $key = $1 }
            push @inner, $ind . '  ' . "\"$key\": "
                . placeholder($ftype, $depth - 1, $ind . '  ', $types, $enums);
        }
        return "{\n" . join(",\n", @inner) . "\n$ind}";
    }
    return '{}';
}

# 全部字段都是 path 参数 → 只用于 URL
sub path_only {
    my ($type) = @_;
    my $fields = $api_types{$type} or return 0;
    return 0 unless @$fields;
    for my $f (@$fields) {
        return 0 unless $f->[2] =~ /path:"/;
    }
    return 1;
}

my %path_vars;
# 每条请求算一个 entry：key 用来判断"文件里是不是已经有这条"，chunk 是写进去的文本，
# vars 是这条请求要用的变量（缺了要补到文件头部，不然 {{id}} 是未定义）。
my (@rest_entries, @grpc_entries);

for my $r (@rest) {
    my $path = $r->{prefix} . $r->{path};
    my %vars;
    while ($path =~ /:([A-Za-z_]\w*)/g) { $vars{$1} = 1 }
    $path =~ s/:([A-Za-z_]\w*)/{{$1}}/g;

    my @h;
    push @h, '### ' . ($r->{title} ne '' ? $r->{title} : $r->{method} . ' ' . $r->{path});
    push @h, $r->{method} . ' {{host}}' . $path;
    push @h, 'Authorization: Bearer {{token}}' if $r->{jwt} ne '';
    $vars{token} = 'CHANGE_ME' if $r->{jwt} ne '';

    my $body = '';
    if (defined $r->{req} && $r->{req} ne '' && !path_only($r->{req}) && $api_types{ $r->{req} }) {
        push @h, 'Content-Type: application/json';
        $body = placeholder($r->{req}, 3, '', \%api_types, {});
    }
    push @rest_entries, {
        key   => $r->{method} . ' ' . $path,
        chunk => join("\n", @h) . ($body ne '' ? "\n\n" . $body : ''),
        vars  => \%vars,
    };
}

for my $g (@grpc) {
    my @h;
    push @h, '### ' . ($g->{title} ne '' ? $g->{title} : $g->{method});
    push @h, 'GRPC {{rpcHost}}/' . $g->{pkg} . '.' . $g->{service} . '/' . $g->{method};

    my $body = '';
    if ($g->{req} ne 'google.protobuf.Empty' && $proto_types{ $g->{req} }) {
        $body = placeholder($g->{req}, 3, '', \%proto_types, \%proto_enums);
    }
    push @grpc_entries, {
        key   => 'grpc:' . $g->{pkg} . '.' . $g->{service} . '/' . $g->{method},
        chunk => join("\n", @h) . ($body ne '' ? "\n\n" . $body : ''),
        vars  => {},
    };
}

# REST 与 gRPC 分文件：GRPC 请求行不是所有 IDE 版本都认（JetBrains 需要较新版本），
# 混在一个文件里会让整份 .http 解析失败、连 REST 都跑不了。分开各自独立。
# 一个模块只有 .proto 时 gRPC 直接落在 $out，不留一个空文件。
my $rest_file = $out;
(my $rpc_file = $out) =~ s/\.http$/.rpc.http/;
my $grpc_file = @rest_entries ? $rpc_file : $rest_file;

sub write_file {
    my ($path, @parts) = @_;
    open my $fh, '>', $path or die "写不了 $path: $!\n";
    print {$fh} join("\n", @parts) . "\n";
    close $fh;
}

# ---- 增量：文件里已经有哪几条 ------------------------------------------------
# 认请求行就够了：REST 看 "METHOD {{host}}/path"，gRPC 看 "GRPC {{rpcHost}}/pkg.Svc/Method"。
# 不认 ### 标题，因为标题是人会改的（顺手写个说明就变了）。
sub existing_keys {
    my ($file) = @_;
    my %k;
    open my $fh, '<', $file or return \%k;
    while (my $l = <$fh>) {
        $k{"$1 $2"} = 1 if $l =~ /^\s*(GET|POST|PUT|DELETE|PATCH|HEAD|OPTIONS)\s+\{\{host\}\}(\S+)/;
        $k{"grpc:$1"} = 1 if $l =~ /^\s*GRPC\s+\{\{rpcHost\}\}\/(\S+)/;
    }
    close $fh;
    return \%k;
}

# 只有文件里已经有对应 host 变量，才认为它是本工具生成的、可以增量补；
# 空文件或被清空过（手写的 .http）就整份重写，否则补进去的请求会缺 @host 跑不了。
sub mergeable {
    my ($file, $marker) = @_;
    return 0 unless -f $file && -s $file;
    open my $fh, '<', $file or return 0;
    while (my $l = <$fh>) {
        if ($l =~ /^\s*\@\Q$marker\E\s*=/) { close $fh; return 1 }
    }
    close $fh;
    return 0;
}

sub existing_vars {
    my ($file) = @_;
    my %v;
    open my $fh, '<', $file or return \%v;
    while (my $l = <$fh>) { $v{$1} = 1 if $l =~ /^\s*\@([A-Za-z_]\w*)\s*=/ }
    close $fh;
    return \%v;
}

# 插到文件头部变量块末尾：先找最后一条 @name = ...，没有就接在开头的注释块后面。
sub insert_vars {
    my ($file, $vars) = @_;
    return unless %$vars;
    open my $fh, '<', $file or return;
    my @lines = <$fh>;
    close $fh;

    my $at = -1;
    for my $i (0 .. $#lines) {
        $at = $i if $lines[$i] =~ /^\s*\@[A-Za-z_]\w*\s*=/;
    }
    if ($at < 0) {
        $at = -1;
        for my $i (0 .. $#lines) {
            last unless $lines[$i] =~ /^#/;
            $at = $i;
        }
    }
    my @add = map { "\@$_ = " . ($vars->{$_} eq '1' ? '1' : $vars->{$_}) . "\n" } sort keys %$vars;
    splice @lines, $at + 1, 0, @add;

    open my $out, '>', $file or die "写不了 $file: $!\n";
    print {$out} @lines;
    close $out;
}

# 只追加契约里有、文件里没有的；已有内容一个字都不动（手填的 @token、临时调试的请求都留着）。
sub merge_into {
    my ($file, $entries) = @_;
    my $have = existing_keys($file);
    my @missing = grep { !$have->{ $_->{key} } } @$entries;
    return 0 unless @missing;

    my %vars;
    for my $e (@missing) {
        my $had = existing_vars($file);
        for my $k (keys %{ $e->{vars} }) {
            $vars{$k} = $e->{vars}{$k} unless $had->{$k};
        }
    }
    insert_vars($file, \%vars);

    open my $fh, '>>', $file or die "写不了 $file: $!\n";
    print {$fh} "\n\n# ---- 契约新增（make http 只补缺，不动已有内容） ----\n";
    for my $e (@missing) { print {$fh} "\n" . $e->{chunk} . "\n" }
    close $fh;

    return scalar @missing;
}

my $need_token = scalar grep { $_->{vars}{token} } @rest_entries;

if (@rest_entries) {
    if ($merge && mergeable($rest_file, "host")) {
        my $n = merge_into($rest_file, \@rest_entries);
        printf "http: %s 已存在，补 %d 条缺失（REST）\n", $rest_file, $n;
    } else {
        my @parts = (
            '# Code generated by `make http` from protocol/ 契约. DO NOT EDIT.',
            '#',
            '# REST 段：来自 .api，路径 / 方法 / 请求体字段全部按契约展开。',
            ($need_token
                ? (
                    '# 先跑 Login，把返回里的 token 粘到下面 @token（替换 CHANGE_ME），再跑带鉴权的请求。',
                    '# 这里给占位值而不是留空：留空在部分 IDE 的 .http 解析器里会直接报错。',
                  )
                : ()),
            '',
            '@host = http://127.0.0.1:8888',
            ($need_token ? '@token = CHANGE_ME' : ()),
            (map { "\@$_ = 1" } grep { $_ ne 'token' } sort keys %path_vars),
        );
        write_file($rest_file, @parts, '', join("\n\n", map { $_->{chunk} } @rest_entries));
        printf "http: %s（REST %d 条）\n", $rest_file, scalar @rest_entries;
    }
}

if (@grpc_entries) {
    if ($merge && mergeable($grpc_file, "rpcHost")) {
        my $n = merge_into($grpc_file, \@grpc_entries);
        printf "http: %s 已存在，补 %d 条缺失（gRPC）\n", $grpc_file, $n;
    } else {
        my @parts = (
            '# Code generated by `make http` from protocol/ 契约. DO NOT EDIT.',
            '#',
            '# gRPC 段：来自 .proto，直连 rpc（不经过 api，也不带 JWT——rpc 不认 Authorization）。',
            '',
            '@rpcHost = 127.0.0.1:8080',
        );
        write_file($grpc_file, @parts, '', join("\n\n", map { $_->{chunk} } @grpc_entries));
        printf "http: %s（gRPC %d 条）\n", $grpc_file, scalar @grpc_entries;
    }
}

if (!@rest_entries && !@grpc_entries) {
    write_file($rest_file, '# protocol/ 下这几个文件里没有可生成的请求：', map {"#   $_"} @inputs);
}
