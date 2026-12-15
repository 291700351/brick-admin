#!/usr/bin/env perl
# 把 .api 契约渲染成 .http 请求集，供 JetBrains HTTP Client / VS Code REST Client 直接执行。
#
# 用法：perl scripts/gen_http.pl protocol/admin/v1/admin.api a.http
#
# 只依赖 core perl（macOS 自带 5.30，不用装模块）。之所以不用 sed/awk：
# 要按 @server 块取 prefix / jwt，再按类型递归拼 JSON，awk 做这个会难维护。
#
# 解析约定（跟着 protocol 里的写法走）：
#   - @server ( ... ) 块里的 prefix 和 jwt 会被继承到该块的每条路由
#   - 路由行：<method> <path> [ (ReqType) ] [ returns (RespType) ]
#   - @handler 上方的 // 注释当请求标题
#   - ReqType 的字段全部带 path:"xxx" 时视为无 body（只走路径参数）
#   - 被 // 整行注释掉的 service 块会被跳过（当前 user/role/menu 三组还没开放）

use strict;
use warnings;

my ($api, $out) = @ARGV;
die "用法: $0 <api 文件> <输出 .http 文件>\n" unless defined $api && defined $out;

open my $fh, '<', $api or die "打不开 $api: $!\n";
my @lines = <$fh>;
close $fh;

# ---- 1. 类型表：Name -> [ [字段名, 类型, 标签], ... ] -------------------------
my %types;
{
    my ($in, $cur) = (0, undef);
    for my $line (@lines) {
        my $l = $line;
        $l =~ s/\r?\n\z//;

        if (!$in) {
            $in = 1 if $l =~ /^type\s*\(/;
            next;
        }
        if ($l =~ /^\)/) {
            $in = 0;
            $cur = undef;
            next;
        }
        if ($l =~ /^\s*([A-Za-z_]\w*)\s*\{\s*$/) {
            $cur = $1;
            $types{$cur} = [];
            next;
        }
        if ($l =~ /^\s*\}\s*$/) {
            $cur = undef;
            next;
        }
        next unless defined $cur;
        # 字段行：Name Type `tag`
        if ($l =~ /^\s*([A-Za-z_]\w*)\s+(\S+)\s*(?:`([^`]*)`)?\s*$/) {
            push @{ $types{$cur} }, [$1, $2, defined $3 ? $3 : ''];
        }
    }
}

# ---- 2. 路由表 ---------------------------------------------------------------
my @routes;
{
    my ($in_server, $in_svc) = (0, 0);
    my (%srv, $comment, $handler);

    for my $line (@lines) {
        my $l = $line;
        $l =~ s/\r?\n\z//;

        # 注释：既可能是标题，也可能是被注释掉的 service
        if ($l =~ m{^\s*//\s*(.*)$}) {
            my $text = $1;
            $text =~ s/\s+$//;
            $comment = $text if $text ne '' && $text !~ /^perm:/;
            next;
        }

        if ($l =~ /^\@server\s*\(/) {
            $in_server = 1;
            %srv = ();
            next;
        }
        if ($in_server) {
            if ($l =~ /^\s*([A-Za-z_]\w*)\s*:\s*(.+?)\s*$/) {
                $srv{$1} = $2;
            }
            $in_server = 0 if $l =~ /^\s*\)\s*$/;
            next;
        }

        if ($l =~ /^service\s+([A-Za-z_][\w-]*)\s*\{/) {
            $in_svc = 1;
            next;
        }
        if ($in_svc && $l =~ /^}/) {
            $in_svc = 0;
            $comment = undef;
            $handler = undef;
            next;
        }
        next unless $in_svc;

        if ($l =~ /^\s*\@handler\s+([A-Za-z_]\w*)/) {
            $handler = $1;
            next;
        }
        if ($l =~ /^\s*(get|post|put|delete|patch|head|options)\s+(\/\S*)(.*)$/i) {
            my ($method, $path, $rest) = (uc $1, $2, $3);
            # returns 之后的括号是响应类型，不能当请求类型：只在 returns 之前找 (Req)
            my ($before_returns) = split /\breturns\b/, $rest, 2;
            my ($req)  = $before_returns =~ /\(([^)]*)\)/;
            my ($resp) = $rest =~ /returns\s*\(([^)]*)\)/;
            push @routes, {
                method  => $method,
                path    => $path,
                req     => $req,
                resp    => $resp,
                title   => defined $comment ? $comment : (defined $handler ? $handler : ''),
                prefix  => defined $srv{prefix} ? $srv{prefix} : '',
                jwt     => defined $srv{jwt} ? $srv{jwt} : '',
            };
            ($comment, $handler) = (undef, undef);
        }
    }
}

# ---- 3. 渲染 -----------------------------------------------------------------
# 渲染一个 JSON 值。$ind 是当前行已有的缩进，嵌套对象靠它对齐。
sub json_value {
    my ($type, $depth, $ind) = @_;
    $type = '' unless defined $type;

    return '[]' if $type =~ /^\[\]/;

    my %num = map { $_ => 1 } qw(int int8 int16 int32 int64 uint uint8 uint16 uint32 uint64 float32 float64);
    return 0       if $num{$type};
    return 'false' if $type eq 'bool';
    return '""'    if $type eq 'string';

    if (my $fields = $types{$type}) {
        return '{}' if $depth <= 0 || !@$fields;
        my @inner;
        for my $f (@$fields) {
            my ($name, $ftype, $tag) = @$f;
            my $key = $name;
            if ($tag =~ /json:"([^",]+)/) {
                $key = $1;
            } elsif ($tag =~ /path:"([^",]+)/) {
                $key = $1;
            }
            push @inner, $ind . '  ' . "\"$key\": " . json_value($ftype, $depth - 1, $ind . '  ');
        }
        return "{\n" . join(",\n", @inner) . "\n$ind}";
    }
    return '{}';
}

# 全部字段都是 path 参数 → 这个类型只用于 URL，不产生 body
sub path_only {
    my ($type) = @_;
    my $fields = $types{$type} or return 0;
    return 0 unless @$fields;
    for my $f (@$fields) {
        return 0 unless $f->[2] =~ /path:"/;
    }
    return 1;
}

my %path_vars;
my @chunks;
for my $r (@routes) {
    my $path = $r->{prefix} . $r->{path};
    while ($path =~ /:([A-Za-z_]\w*)/g) {
        $path_vars{$1} = 1;
    }
    $path =~ s/:([A-Za-z_]\w*)/{{$1}}/g;

    my @h;
    push @h, '### ' . ($r->{title} ne '' ? $r->{title} : $r->{method} . ' ' . $r->{path});
    push @h, $r->{method} . ' {{host}}' . $path;
    push @h, 'Authorization: Bearer {{token}}' if $r->{jwt} ne '';

    my $body = '';
    if (defined $r->{req} && $r->{req} ne '' && !path_only($r->{req}) && $types{ $r->{req} }) {
        push @h, 'Content-Type: application/json';
        $body = json_value($r->{req}, 3, '');
    }

    push @chunks, join("\n", @h) . ($body ne '' ? "\n\n" . $body : '');
}

my @var_names = sort keys %path_vars;
my @head = (
    '# Code generated by `make http` from ' . $api . '. DO NOT EDIT.',
    '#',
    '# JetBrains HTTP Client / VS Code REST Client 直接打开即可执行。',
    '# 先跑 Login 把返回的 token 填到 @token，再执行带鉴权的请求。',
    '',
    '@host = http://127.0.0.1:8888',
    '@token =',
);
push @head, map { "\@$_ = 1" } @var_names;

my $content = join("\n", @head) . "\n\n" . join("\n\n", @chunks) . "\n";

open my $ofh, '>', $out or die "写不了 $out: $!\n";
print {$ofh} $content;
close $ofh;

printf "http: %s -> %s (%d 条请求)\n", $api, $out, scalar @routes;
