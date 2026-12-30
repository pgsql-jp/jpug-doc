#! /bin/sh
# This script divides each release in the release notes file (release-NN.sgml)
# into regions with markers, and lists the regions, so that the translation
# work can be shared out: each translator takes one region and translates it
# in release-NN.sgml directly.
#
# Every release (i.e. every <sect1>: NN.0, NN.1, ...) is divided into regions of
# about lines_per_part lines (at most max_parts regions; a release of
# lines_per_part lines or less is one region). The region K of the release
# NN.M is enclosed by the comments
#
#   <!-- part-release-NN.M-K-start -->
#   <!-- part-release-NN.M-K-end -->
#
# The markers are inserted only into the releases which have none, so the
# markers already inserted (or moved by hand) are never changed, and the
# releases added later (NN.1, NN.2, ...) get their markers when this script
# is run again. Only these comment lines are added to release-NN.sgml.
#
# The regions are cut at the beginning of a <sect2>-<sect5> or <listitem>
# which is nearest to the ideal position. They do not need to be whole
# elements, because the file is not split.
#
# The list of the regions is written to the standard output in Markdown, with
# a check box for each region (to be pasted into a GitHub issue), the line
# range, the number of lines and the number of lines with 《 (《機械翻訳》,
# 《未レビュー》 etc., i.e. the lines which still need work).
#
# Usage: ./mark-releasenote.sh [-l] [release-NN.sgml]
#   -l  only list the regions; release-NN.sgml is never changed
#   If no file is given, the release-NN.sgml with the largest NN in the
#   current directory is used. Run this script in doc/src/sgml.

# 1つの担当範囲の目安の行数と、1つのリリースを分ける範囲の最大数。
#   範囲の数 = ceil(リリースの行数 / lines_per_part)  ただし max_parts を上限とする
# lines_per_part=200, max_parts=10 の場合:
#   200行以下: 1つ / 400行まで: 2つ / 600行まで: 3つ / ... / 1801行以上: 10個
lines_per_part=200
max_parts=10

listonly=0
if [ "$1" = "-l" ]; then
    listonly=1
    shift
fi

if [ $# -ge 1 ]; then
    src=$1
else
    src=`ls release-[1-9]*.sgml 2>/dev/null | grep -v '^release-[0-9]*\.[0-9]*\.[0-9]*\.sgml$' | sort -t- -k2 -n | tail -1`
fi

if [ -z "$src" ] || [ ! -f "$src" ]; then
    echo "mark-releasenote.sh: release notes file not found: ${src:-release-NN.sgml}" >&2
    exit 1
fi

base=`basename "$src" .sgml`	# e.g. release-19

if grep -q "^<!-- split-$base" "$src"; then
    echo "mark-releasenote.sh: WARNING: old markers '<!-- split-$base... -->' found in $src; they are ignored and should be removed" >&2
fi

prog='
# innermost <sectN> id at each line, <sect1> releases, candidates of the cuts and markers
function parse(    i, line, lv, id, inc, sp, cur, t, a, n) {
    inc = 0; sp = 0; cur = 0; nrel = 0
    for (i = 1; i <= NR; i++) {
        line = L[i]
        curid[i] = (sp ? stack[sp] : "")
        if (inc) { if (line ~ /-->/) inc = 0; continue }
        if (line ~ /^[ \t]*<sect[1-5][ >]/) {
            lv = substr(line, index(line, "<sect") + 5, 1) + 0
            id = line
            if (id ~ /id="/) { sub(/^.*id="/, "", id); sub(/".*$/, "", id) } else id = "sect" lv
            stack[++sp] = id; level[sp] = lv; curid[i] = id
            if (lv == 1) {
                cur = 0
                if (id == base) { nrel++; cur = nrel; ver[cur] = 0 }
                else if (id ~ ("^" base "-[0-9]+$")) { nrel++; cur = nrel; ver[cur] = substr(id, length(base) + 2) + 0 }
                if (cur) { s1[cur] = i; ncand[cur] = 0; nmark[cur] = 0 }
            } else if (cur) cc[cur, ++ncand[cur]] = i
        } else if (line ~ /^[ \t]*<listitem[ >]/) {
            if (cur) cc[cur, ++ncand[cur]] = i
        } else if (line ~ /^[ \t]*<\/sect[1-5]>/) {
            curid[i] = stack[sp]
            if (level[sp] == 1 && cur) { e1[cur] = i; cur = 0 }
            sp--
        } else if (line ~ ("^<!-- part-" base "\\.[0-9]+-[0-9]+-(start|end) -->$")) {
            t = line; sub("^<!-- part-" base "\\.", "", t)
            split(t, a, /[- ]/)
            if (cur) {
                if (a[3] == "start") mstart[cur, a[2] + 0] = i; else mend[cur, a[2] + 0] = i
                if (a[2] + 0 > nmark[cur]) nmark[cur] = a[2] + 0
            }
        }
        if (line ~ /<!--/ && line !~ /-->/) inc = 1
    }
}

function label(r) { return substr(base, 9) "." ver[r] }

# Decide where to put the markers of the release r.
function plan(r,    body, n, k, j, ideal, prev, b, v) {
    if (ncand[r] < 1 || !e1[r]) return 0
    body = e1[r] - cc[r, 1]
    n = int((body + lpp - 1) / lpp)
    if (n < 1) n = 1
    if (n > maxp) n = maxp
    if (n > ncand[r]) n = ncand[r]
    v = label(r)
    before[cc[r, 1]] = before[cc[r, 1]] "<!-- part-" base "." ver[r] "-1-start -->\n"
    prev = 1
    for (k = 1; k < n; k++) {
        ideal = cc[r, 1] + k * body / n
        for (j = prev + 1; j < ncand[r]; j++)
            if (cc[r, j + 1] > ideal) break
        # j is the last candidate before the ideal position, or the one after it, whichever is nearer
        if (j < ncand[r] && (cc[r, j + 1] - ideal) < (ideal - cc[r, j]) && j + 1 > prev) j++
        if (j <= prev) j = prev + 1
        if (j > ncand[r]) break
        b = cc[r, j]
        before[b] = before[b] "<!-- part-" base "." ver[r] "-" k "-end -->\n<!-- part-" base "." ver[r] "-" (k + 1) "-start -->\n"
        prev = j
    }
    before[e1[r]] = before[e1[r]] "<!-- part-" base "." ver[r] "-" (prev == 1 && n == 1 ? 1 : k) "-end -->\n"
    return k
}

function list(    r, K, s, e, i, cnt, n, a, b) {
    print "# " base ".sgml の担当範囲"
    print ""
    print "行番号は " base ".sgml のものです。《》付き行 = 《機械翻訳》《未レビュー》などが付いている行（要対応）。"
    for (r = 1; r <= nrel; r++) {
        print ""
        n = e1[r] - s1[r] + 1
        print "## " label(r) "（" n "行、範囲 " nmark[r] "個）"
        if (nmark[r] == 0) { print "- （マーカー未挿入。-l を付けずに実行してください）"; continue }
        for (K = 1; K <= nmark[r]; K++) {
            s = mstart[r, K]; e = mend[r, K]
            if (!s || !e) { print "- [ ] " base "." ver[r] "-" K " : マーカーが不完全です"; continue }
            cnt = 0
            for (i = s + 1; i < e; i++) if (L[i] ~ /《/) cnt++
            a = curid[s + 1]
            for (i = e - 1; i > s && L[i] ~ /^[ \t]*$/; i--) ;
            b = curid[i]
            printf "- [ ] %s.%d-%d : %d〜%d行（%d行、《》付き %d行） %s%s\n", substr(base, 1), ver[r], K, s, e, e - s + 1, cnt, a, (a == b ? "" : " 〜 " b)
        }
    }
}

{ L[NR] = $0 }
END {
    parse()
    if (mode == "list") { list(); exit }
    ninserted = 0
    for (r = 1; r <= nrel; r++) {
        if (nmark[r] > 0) continue
        k = plan(r)
        if (k > 0) { ninserted++; printf "mark-releasenote.sh: %s: %d region(s) marked\n", label(r), k > "/dev/stderr" }
    }
    for (i = 1; i <= NR; i++) {
        if (i in before) printf "%s", before[i]
        print L[i]
    }
}
'

if [ $listonly -eq 0 ]; then
    tmp="$src.mark.tmp"
    awk -v mode=insert -v base="$base" -v lpp="$lines_per_part" -v maxp="$max_parts" "$prog" "$src" > "$tmp" || { rm -f "$tmp"; exit 1; }
    if cmp -s "$tmp" "$src"; then
        rm -f "$tmp"
    else
        mv "$tmp" "$src"
    fi
fi

awk -v mode=list -v base="$base" -v lpp="$lines_per_part" -v maxp="$max_parts" "$prog" "$src"
