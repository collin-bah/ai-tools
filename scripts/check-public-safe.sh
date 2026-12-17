#!/usr/bin/env bash
# Fails when files look like they contain secrets, client details, or personal data.
#
#   scripts/check-public-safe.sh [FILE...]   the files given, or all tracked and not-ignored untracked files
#   scripts/check-public-safe.sh --staged    staged content (pre-commit hook)
#   scripts/check-public-safe.sh --history   every blob reachable from any ref (pre-push hook and CI)
#
# Prints path:line:rule:masked-match for each finding and exits 1 if there are any.
# A line containing the marker public-safe:allow is skipped; use it only for justified exceptions.
# local/denylist.txt (gitignored) holds confidential terms such as client or agency names, one per
# line, matched case-insensitively. It stays local because publishing the list would leak the terms.

set -euo pipefail
cd "$(git rev-parse --show-toplevel)"

read -r -d '' SCAN <<'PERL' || true
use strict;
use warnings;

my ($mode, $deny_file, $map_file) = @ARGV;

my @deny;
if (open my $fh, '<', $deny_file) {
    while (my $t = <$fh>) {
        $t =~ s/^\s+|\s+$//g;
        push @deny, qr/\Q$t\E/i if length $t && $t !~ /^#/;
    }
}

my $doc_account = qr/^(?:(\d)\1{11}|123456789012|210987654321|(\d)\2{3}(\d)\3{3}(\d)\4{3})$/;
my %doc_ip = map { $_ => 1 } qw(10.0.0.0 10.0.0.1 10.255.255.255 172.16.0.0 172.31.255.255 192.168.0.0 192.168.0.1 192.168.1.1 192.168.255.255);
my $placeholder = qr/^(?:x+|\*+|\.+|<[^>]*>|\[[^\]]*\]|\{[^}]*\}|\$\{?[\w.]+\}?|%\w+%|changeme|placeholder|redacted|(?:example|your|dummy|fake|test|sample)[\w-]*|none|null|true|false)$/i;

sub secretish {
    my $v = shift;
    return 0 if length($v) < 8 || $v =~ $placeholder || $v =~ m{://} || $v =~ /\s/;
    return $v =~ /\d/ && $v =~ /[A-Za-z]/;
}

sub ip_reportable {
    my $ip = shift;
    return 0 if grep { $_ > 255 } split /\./, $ip;
    return !$doc_ip{$ip};
}

my @rules = (
    [ 'private-key',       qr/-----BEGIN[A-Z ]*PRIVATE KEY-----/ ],
    [ 'aws-access-key',    qr/\b((?:AKIA|ASIA)[A-Z0-9]{16})\b/, sub { $_[0] !~ /EXAMPLE$/ } ],
    [ 'aws-arn-account',   qr/\barn:aws[\w-]*:[\w-]*:[\w-]*:(\d{12}):/, sub { $_[0] !~ $doc_account } ],
    [ 'aws-account-id',    qr/(?<![\w.-])(\d{12})(?![\w.-])/, sub { $_[0] !~ $doc_account } ],
    [ 'ec2-instance-id',   qr/\b(i-[0-9a-f]{8,17})\b/ ],
    [ 'email',             qr/(?<![\w.%+:\/-])([A-Za-z0-9._%+-]+@[A-Za-z0-9-]+(?:\.[A-Za-z0-9-]+)*\.[A-Za-z]{2,})\b/,
                           sub { $_[0] !~ /\@(?:example\.(?:com|org)|users\.noreply\.github\.com)$/i } ],
    [ 'ssn',               qr/(?<![\w-])((?!000|666|9\d\d)\d{3}-(?!00)\d{2}-(?!0000)\d{4})(?![\w-])/ ],
    [ 'phone',             qr/(?<![\w.+-])((?:\+?1[ .-]?)?(?:\(\d{3}\) ?|\d{3}[ .-])\d{3}[ .-]\d{4})(?![\w-])/ ],
    [ 'private-ipv4',      qr/(?<![\w.])(10(?:\.\d{1,3}){3}|172\.(?:1[6-9]|2\d|3[01])(?:\.\d{1,3}){2}|192\.168(?:\.\d{1,3}){2})(?![\w.])/,
                           \&ip_reportable ],
    [ 'gov-mil-host',      qr/\b((?:[a-z0-9-]+\.)+(?:gov|mil))\b/i ],
    [ 'jwt',               qr/\b(eyJ[A-Za-z0-9_-]{8,}\.eyJ[A-Za-z0-9_-]{8,}\.[A-Za-z0-9_-]{8,})/ ],
    [ 'secret-assignment', qr/(?:api[_-]?key|apikey|token|secret|passw(?:or)?d)\w*["']?\s*[:=]\s*(?:"([^"\r\n]*)"|'([^'\r\n]*)'|([^\s"',;#)]+))/i,
                           \&secretish ],
);

my ($files, $hits) = (0, 0);

sub mask {
    my $s = shift;
    return '****' if length $s <= 4;
    my $hidden = length($s) - 2;
    return substr($s, 0, 2) . ('*' x ($hidden > 8 ? 8 : $hidden));
}

sub scan {
    my ($name, $data) = @_;
    return if index(substr($data, 0, 8000), "\0") >= 0;
    $files++;
    my $ln = 0;
    for my $line (split /\n/, $data) {
        $ln++;
        $line =~ s/\r$//;
        next if index($line, 'public-safe:allow') >= 0;
        for my $rule (@rules) {
            my ($id, $re, $reportable) = @$rule;
            while ($line =~ /$re/g) {
                my $m = defined $1 ? $1 : defined $2 ? $2 : defined $3 ? $3 : $&;
                next if $reportable && !$reportable->($m);
                print "$name:$ln:$id:", mask($m), "\n";
                $hits++;
            }
        }
        for my $d (@deny) {
            if ($line =~ $d) { print "$name:$ln:denylist:", mask($&), "\n"; $hits++; }
        }
    }
}

if ($mode eq 'files') {
    local $/ = "\0";
    while (my $f = <STDIN>) {
        chomp $f;
        next unless -f $f;
        open my $fh, '<:raw', $f or next;
        my $data = do { local $/; <$fh> };
        scan($f, defined $data ? $data : '');
    }
} else {
    my %path;
    open my $m, '<', $map_file or die "cannot read $map_file\n";
    while (<$m>) {
        chomp;
        my ($sha, $p) = split / /, $_, 2;
        $path{$sha} = $p unless exists $path{$sha};
    }
    binmode STDIN;
    while (defined(my $hdr = <STDIN>)) {
        my ($sha, $type, $size) = split ' ', $hdr;
        next unless defined $size;
        my $data = '';
        while (length($data) < $size) { last unless read(STDIN, $data, $size - length($data), length($data)); }
        read(STDIN, my $nl, 1);
        my $label = $mode eq 'history' ? "$path{$sha}\@" . substr($sha, 0, 8) : $path{$sha};
        scan($label, $data);
    }
}

print STDERR "public-safe: $files file(s) scanned, $hits finding(s)\n";
exit($hits ? 1 : 0);
PERL

deny=local/denylist.txt
map=$(mktemp)
trap 'rm -f "$map" "$map.names"' EXIT

case "${1:-}" in
  --history)
    git rev-list --all --objects \
      | git cat-file --batch-check='%(objecttype) %(objectname) %(rest)' \
      | awk '$1 == "blob" && !seen[$2]++ { sub(/^blob /, ""); print }' > "$map"
    cut -d ' ' -f 1 "$map" | git cat-file --batch | perl -e "$SCAN" history "$deny" "$map"
    ;;
  --staged)
    git diff --cached --name-only --diff-filter=ACMR -z > "$map.names"
    [ -s "$map.names" ] || exit 0
    xargs -0 git ls-files -s -- < "$map.names" | awk -F '\t' '{ split($1, a, " "); print a[2] " " $2 }' > "$map"
    cut -d ' ' -f 1 "$map" | git cat-file --batch | perl -e "$SCAN" staged "$deny" "$map"
    ;;
  *)
    if [ $# -gt 0 ]; then printf '%s\0' "$@"; else git ls-files -z --cached --others --exclude-standard; fi \
      | perl -e "$SCAN" files "$deny"
    ;;
esac
