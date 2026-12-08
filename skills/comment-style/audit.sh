#!/usr/bin/env bash
# Reports the comment shapes the comment-style skill forbids, and the comment density, for one file.
#
#     bash audit.sh <file>       # every kind, as advice
#     bash audit.sh --staged     # the history kinds, on the lines the staged commit adds
#
# <file>: prints `  [<kind>]` and each hit under it as `    <line>:<text>`, then the density, or
# `  clean: <file>`. Heuristic: a hit costs a glance, never a failed build. It exits 0 on findings
# and 1 only when the file can't be read. A Markdown file is read for the history kinds alone, in
# its prose outside code fences and code spans.
# --staged: reads the code files, SKILL.md files and agents/*.md of the staged diff. Prints
# `<path>:<line>: [<kind>: <what to write>; ...] <the line>` per added comment line with a history
# kind, then one `comment-style: refused: ...` line, and exits 1; with none it prints nothing and
# exits 0. Never a hit: text inside a code span, a line the commit leaves unchanged, one whose text
# the same diff removes somewhere (a move or a new indent), one the scan cannot place in code for
# certain, and a file under a vendor, vendored, third_party, third-party or node_modules folder or
# named *.min.js or *.min.css. A merge, cherry-pick, revert or rebase step being concluded is not
# read. Exits with git's status when the diff cannot be read.

set -uo pipefail

HEADER_MAX=20

# story_scan <file|diff> [<path>]: the history kinds, over one file's text or a full-context diff on
# stdin. It reads a comment more strictly than comment_lines below, since its hit can refuse a
# commit: a heredoc body, a string that spans lines, an indented usage line and a code span are
# never one. A shell string that spans lines is read for `#` lines only where it is a program handed
# to awk, sed or another interpreter. Over a diff only the rules marked b are read.
story_scan() {
    LC_ALL=C awk -v mode="$1" -v path="${2:-}" -v cap="$HEADER_MAX" '
        # rule(<where>, <label>, <regex>): <where> holds c for comments, m for Markdown prose,
        # b where the shape refuses a commit (a rule without it is advice in the audit of a file)
        # and s where the regex reads the text as written, not lowercased. The label is
        # `<kind>: <what to write instead>`, with no semicolon: a row joins its labels with one.
        function rule(where, label, re,    low) {
            nr++; rw[nr] = where; rl[nr] = label; rr[nr] = re; low = tolower(re)
            if (index(where, "c")) { allc = alt(allc, low); if (index(where, "b")) blkc = alt(blkc, low) }
            if (index(where, "m")) { allm = alt(allm, low); if (index(where, "b")) blkm = alt(blkm, low) }
        }
        function alt(a, b) { return a == "" ? b : a "|" b }
        BEGIN {
            q = sprintf("%c", 39)       # a single quote, which this program cannot spell
            B = "(^|[^a-z0-9_])"; E = "([^a-z0-9_]|$)"
            D = "20[0-9][0-9]-[01][0-9]-[0-3][0-9]"
            MON = "(jan|feb|mar|apr|jun|jul|aug|sept?|oct|nov|dec|january|february|march|april|may|june|july|august|september|october|november|december)"
            N = "~?[0-9][0-9.,]*(-[0-9][0-9.]*)?"
            T = "(ms|s|secs?|seconds?|mins?|minutes?|hours?|hrs?)"
            ABOUT = "(about|around|roughly|approximately|nearly|almost)"
            MANY = "[0-9]+ times|(two|three|four|five|six|seven|eight|nine|ten|several|many|a few) times"
            HEX = "[0-9a-f][0-9a-f][0-9a-f][0-9a-f][0-9a-f][0-9a-f][0-9a-f]+"
            REF = "(see|per|cf[.]?|because of|due to|workaround for|regression from|follow-up to|tracked in|reported in|introduced in|broken by|reverted in|added in|removed in|changed in|landed in|fixed in|fix for)"
            TKT = "((the )?(issue|pr|pull request|bug|ticket) )?#[0-9]+"
            WHEN = "( again| first| last)?[:,]?( on| in| at)? "
            FIX = "(fixes|closes|after)"

            # A plain date in the prose of a skill is an example or a table cell: no rule for it there.
            L = "incident date: write what the code does, the commit message holds the date"
            rule("cb", L, "(^|[ ([,;])" D "($|[] ),;:]|[.]( |$))|" B MON "[.,]? 20[0-9][0-9]" E)
            rule("cmb", L, B "(reproduced|seen|noticed|happened|bit|broke|failed)" WHEN D)
            rule("cb", L, B "(fixed|added|changed|since|as of|hung on|crashed on|died on|froze on|stalled on|leaked on)" WHEN D)

            L = "measurement from one run: keep the limit the code enforces, the commit message holds the reading"
            rule("cmb", L, B "took( " ABOUT ")? " N " ?" T E)
            rule("cb", L, B "(spent|measured|clocked)( in)?( at)?( " ABOUT ")? " N " ?" T E)
            rule("cb", L, B ABOUT " " N " ?" T E "|~[0-9][0-9.]*(-[0-9][0-9.]*)? ?" T E)
            rule("cb", L, B "(took|takes|costs?) " ABOUT " (half )?(a|an|one|two|three|four|five|ten) (ms|seconds?|minutes?|hours?)" E)
            rule("cb", L, B "p(50|75|90|95|99)" E "|" B "(benchmarked|profiled) (on|at|with|under|over|across)" E)
            rule("cb", L, B "[0-9][0-9.]*( ?x| ?%| times) (faster|slower|quicker|cheaper)" E)

            L = "incident: say what the code prevents, the commit message holds the story"
            rule("cmb", L, B "(observed|caught|audited|reported|found|hit)" WHEN D)
            rule("cmb", L, B "reproduced (twice|" MANY ")" E "|" B "(seen|noticed|happened|reported) (once|twice|" MANY ")" E)
            rule("cmb", L, B "(bit|bitten|burned|burnt) (us|me|him|her|them|the owner|a session|the ([a-z]+ )?sessions?|[a-z]+ sessions)" E)
            rule("cb", L, B "once (wrote|hid|broke|took|ate|gave|fell|saw|threw|chose|forgot|froze|stole|tore)" E "|" B "once (left|lost|shipped|sent|made|cost|deleted|dropped|printed|missed)( (a|an|the|one|every|all|its)" E "|$)")
            rule("cb", L, B "(hid|went unnoticed|slipped through|slipped past|earlier today|earlier this week|turned out)" E)
            rule("cb", L, B "(the hard way|in hindsight|last night|this morning|the other day|we hit this)" E "|(^ *|[^a-z0-9_ ]|[^e] |[^h]e |(^|[^t])he )last week" E)
            rule("cb", L, B "(was|were|been|we|i) noticed" E "|" B "we observed" E)
            rule("cb", L, B "(lost|failed|broke|happened|flagged|reproduced|observed) on (one|a single|my|the other) (machine|laptop|day)" E)
            rule("cmb", "incident in a reason line: the test ledger holds it", "[(|;] *bit:")

            L = "issue or commit number as the reason: say the reason, the commit message holds the number"
            rule("cb", L, B "(" REF "|" FIX ") " TKT E "|[(]" TKT "[)]|" B "(" REF "|" FIX ") (pr|pull request) [0-9]+" E)
            rule("cb", L, B "commit " HEX E "|" B "(since|after|before) " HEX E "|" B HEX " (broke|fixed|introduced|reverted|regressed)" E)

            L = "who said or decided: give the reason, the decisions file holds who"
            rule("cb", L, B "we (chose|decided|agreed|picked|settled|went with|tried|measured|switched|learned|learnt|thought|wanted)" E "|" B "i (decided|chose|agreed|tried|measured|noticed|thought|wanted)" E)
            rule("cb", L, B "as (agreed|discussed)" E "|" B "as decided (in|on|with|at|during)" E "|" B "per (the|our) (discussion|review|meeting|call|thread|chat|conversation)" E)
            rule("cb", L, B "(said|insisted|complained|ruled)[,:]? [\"" q "]|" B "in (his|her) (own )?words" E)
            rule("csb", L, "[a-z,;:] [A-Z][a-z]+ (said|asked|wanted)([^A-Za-z0-9_]|$)")

            L = "assumes how many machines or people: say another machine, each owner"
            rule("cb", L, B "the other (machine|laptop|computer|pc|desktop|owner|person|developer|maintainer|collaborator|contributor)(" q "s)?" E)
            rule("cb", L, B "both (machines|laptops|computers)" E "|" B "(the|my|his|her|our|these|those) (two|three|2|3) (machines|laptops|computers|owners|people)" E)
            rule("cb", L, B "(my|his|her) (laptop|desktop|machine|pc|computer)" E "|" B "the second (machine|laptop|computer)" E)

            # What stands before the quote that opens a program: an interpreter with no other
            # quoted word after it, or a shell and its -c. An assignment whose quote ends the line
            # may hold a program or a fixture, so a diff does not judge its lines.
            PROG = "(^|[^A-Za-z0-9_])((awk|gawk|sed|perl|ruby|jq|python[0-9.]*|PY)[^A-Za-z0-9_" q "][^" q "]*|(bash|sh) ([^" q "]* )?-c +)$"
            ASSIGN = "^[[:space:]]*[A-Za-z_][A-Za-z0-9_]*=$"
            TRI = "\"\"\"|" q q q
            QUICK = "[\"" q "#<\\\\]"
            HERE = "^<<-?[[:space:]]*(" q "[^" q "]+" q "|\"[^\"]+\"|[\\\\]?[A-Za-z_][A-Za-z0-9_.-]*)"
            if (mode == "file") begin_file(path)
        }
        # Sets lang for the path: sh, py, md, x (one marker and nothing else to know), ? (no
        # extension: line 1 decides) or "" for a file that is not read.
        function begin_file(p,    b, e) {
            file = p; ln = 0; lang = mark = qs = hd = prev = ""
            cblock = prog = str = doc = block = fence = hlen = sp = xq = xb = temp = unsure = html = mdcode = 0; head = mdblank = 1
            # Code a project took in from elsewhere is not its own to reword.
            if (mode == "diff" && (p ~ /(^|\/)(vendor|vendored|third_party|third-party|node_modules)\// || p ~ /[.]min[.](js|css)$/)) return
            b = p; sub(/.*\//, "", b); e = b
            if (!sub(/.*[.]/, "", e)) e = ""
            if (e == "md") { if (mode == "file" || b == "SKILL.md" || p ~ /(^|\/)agents\/[^\/]+$/) lang = "md" }
            else if (e == "sh" || e == "bash") lang = "sh"
            else if (e == "py") lang = "py"
            else if (e ~ /^(toml|yaml|yml|rb|conf)$/) { lang = "x"; mark = "#" }
            else if (e ~ /^(rs|c|h|cpp|go|java|js|mjs|cjs|ts|tsx|jsx|css|kt|swift|html)$/) { lang = "x"; mark = "//"; cblock = 1 }
            else if (e ~ /^(sql|lua|hs)$/) { lang = "x"; mark = "--" }
            else if (e == "") lang = "?"
            if (lang ~ /^(sh|py|[?])$/) mark = "#"
        }
        # The text of an own-line comment, "" for an indented usage or example line.
        function own(s) {
            sub("^[[:space:]]*(" mark ")+[/!]?", "", s)
            return (s ~ /^(    |\t)/) ? "" : s
        }
        function trim(s) { sub(/^[[:space:]]+/, "", s); return s }
        # A trailing comment: the first marker with no quote or backtick left open before it.
        function tail(s,    rest, off, pre, d, a, k) {
            rest = s; off = 0
            while (match(rest, "[[:space:]]" mark "[[:space:]]")) {
                pre = substr(s, 1, off + RSTART); gsub(/\\./, "", pre)
                d = gsub(/"/, "", pre); a = gsub(q, "", pre); k = gsub(/`/, "", pre)
                if (d % 2 == 0 && a % 2 == 0 && k % 2 == 0) return substr(s, off + RSTART + RLENGTH)
                off += RSTART; rest = substr(s, off + 1)
            }
            return ""
        }
        # An arithmetic (( is still open at the end of the text, so a << after it is a shift.
        function shifting(pre,    t, o) { t = pre; o = gsub(/\(\(/, "", t); t = pre; return o > gsub(/\)\)/, "", t) }
        # The keyword of length 4 at i, standing as a word of its own.
        function word(s, i, k) { return substr(s, i, 4) == k && (i == 1 || substr(s, i - 1, 1) ~ /[[:space:];(]/) && substr(s, i + 4, 1) ~ /^([[:space:];)]|$)/ }
        # One shell line, from the state the line before left open: qs is the open quote (or $
        # inside an ANSI-C string), and each $( or ${ still open has a level on the stack holding
        # the quote to return to. Returns the comment text of the line; unsure is set where that
        # text sits in a string that may be a fixture.
        function shlex(s,    i, n, c, d, com, w, was) {
            if (hd != "") { w = s; if (hdtab) sub(/^\t+/, "", w); if (w == hd) hd = ""; return "" }
            com = ""
            if (qs == "" && (!sp || ty[sp] == "(")) {
                if (s ~ /^[[:space:]]*#/) return own(s)
                if (!sp && s !~ QUICK) return ""
            } else if (qs == q && prog && s ~ /^[[:space:]]*#/) { com = own(s); unsure = (prog == 2) }
            # A program that steps out of its quotes for one character is the same program after it.
            was = (qs == q) ? prog : 0
            n = length(s)
            for (i = 1; i <= n; i++) {
                c = substr(s, i, 1)
                if (qs == q) { if (c == q) qs = ""; continue }
                if (qs == "$") { if (c == "\\") i++; else if (c == q) qs = ""; continue }
                if (c == "\\") { i++; continue }
                if (c == "$" && (d = substr(s, i + 1, 1)) != "" && index("({", d)) { st[++sp] = qs; ty[sp] = d; dp[sp] = 1; cs[sp] = 0; qs = ""; i++; continue }
                if (qs == "\"") { if (c == "\"") qs = ""; continue }
                if (c == "\"") { qs = c; continue }
                if (c == q) {
                    qs = (i > 1 && substr(s, i - 1, 1) == "$") ? "$" : q; w = substr(s, 1, i - 1)
                    prog = was ? was : (w ~ PROG) ? 1 : (i == n && w ~ ASSIGN) ? 2 : 0
                    continue
                }
                if (sp && ty[sp] == "(") {
                    # The ) that ends a case pattern closes nothing.
                    if (c == "c" && word(s, i, "case")) cs[sp]++
                    else if (c == "e" && cs[sp] && word(s, i, "esac")) cs[sp]--
                    else if (c == "(") dp[sp]++
                    else if (c == ")" && !(dp[sp] == 1 && cs[sp]) && !--dp[sp]) { qs = st[sp--]; continue }
                }
                # Inside ${ } a # is an operator and nothing opens a heredoc.
                if (sp && ty[sp] == "{") { if (c == "}") qs = st[sp--]; continue }
                if (c == "#" && (i == 1 || substr(s, i - 1, 1) ~ /[[:space:];]/)) return substr(s, i + 1)
                # A heredoc opens, unless the << is a shift or the start of a here-string.
                if (c == "<" && substr(s, i, 2) == "<<" && substr(s, i, 3) != "<<<" && substr(s, i - 1, 1) != "<" &&
                    !shifting(substr(s, 1, i - 1)) && match(substr(s, i), HERE)) {
                    hd = substr(s, i, RLENGTH); hdtab = (hd ~ /^<<-/)
                    sub(/^<<-?[[:space:]]*\\?/, "", hd); gsub("[\"" q "]", "", hd)
                }
            }
            return com
        }
        # A triple-quoted string is a docstring where it opens the file or follows a line ending in
        # a colon; anywhere else it is data. A comment line opens and closes none.
        function pylex(s,    t, n) {
            if (!str && !doc && s ~ /^[[:space:]]*#/) return own(s)
            t = s; n = gsub(TRI, "&", t)
            if (str) { if (n % 2) str = 0; return "" }
            if (doc) { if (n % 2) doc = 0; return trim(s) }
            if (n > 0 && s ~ ("^[[:space:]]*[rRuUbBfF]?[rRuUbBfF]?(" TRI ")") && (prev == "" || prev ~ /:[[:space:]]*$/)) {
                doc = n % 2; prev = "."; return trim(s)
            }
            if (n % 2) { str = 1; prev = s; return "" }
            if (s !~ /^[[:space:]]*$/) prev = s
            return tail(s)
        }
        # A language whose strings this scan does not read: a quote or a backtick left open on an
        # earlier line makes the place of this one unsure.
        function xlex(s,    t) {
            if (cblock && block) { if (s ~ /\*\/|-->/) block = 0; return trim(s) }
            unsure = (xq || xb)
            if (!unsure) {
                if (cblock && s ~ /^[[:space:]]*(\/\*|<!--)/) { block = (s !~ /\*\/|-->/); return trim(s) }
                if (s ~ ("^[[:space:]]*" mark)) return own(s)
            }
            t = s; gsub(/\\./, "", t); gsub(q "\"" q, "", t)
            if (gsub(/"/, "", t) % 2) xq = !xq
            if (gsub(/`/, "", t) % 2) xb = !xb
            return (s ~ ("^[[:space:]]*" mark)) ? own(s) : tail(s)
        }
        # The prose of a Markdown line: none in a fence (which only a run of its own character, as
        # long or longer, closes), in a code block indented after a blank line, in a table row or
        # in an HTML comment.
        function mdlex(s,    t, i, j) {
            if (match(s, /^[[:space:]]*(```+|~~~+)/)) {
                t = substr(s, RSTART, RLENGTH); sub(/^[[:space:]]+/, "", t)
                if (!fence) { fence = length(t); fch = substr(t, 1, 1) }
                else if (substr(t, 1, 1) == fch && length(t) >= fence && substr(s, RSTART + RLENGTH) ~ /^[[:space:]]*$/) fence = 0
                return ""
            }
            if (fence) return ""
            if (s ~ /^[[:space:]]*$/) { mdblank = 1; mdcode = 0; return "" }
            if (s ~ /^(    |\t)/ && (mdblank || mdcode)) { mdcode = 1; return "" }
            mdblank = mdcode = 0
            if (s ~ /^[[:space:]]*[|]/) return ""
            t = s
            if (html) { if (!(i = index(t, "-->"))) return ""; t = substr(t, i + 3); html = 0 }
            while ((i = index(t, "<!--"))) {
                if (!(j = index(substr(t, i + 4), "-->"))) { t = substr(t, 1, i - 1); html = 1; break }
                t = substr(t, 1, i - 1) substr(t, i + j + 6)
            }
            return t
        }
        function strip(s) { gsub(/^[[:space:]]+|[[:space:]]+$/, "", s); return s }
        # read_line(<line>, <added>): keeps the file state on every line, judges only an added one.
        function read_line(s, added,    t, low, i, did, sc, kinds) {
            ln++; sub(/\r$/, "", s); unsure = 0
            if (lang == "?") lang = (ln == 1 && s ~ /^#!.*[^a-z](ba|da|k|z)?sh([^a-z]|$)/) ? "sh" : (ln == 1 && s ~ /^#!.*python/) ? "py" : ""
            if (lang == "") return
            if (lang == "md") t = mdlex(s)
            else {
                t = (lang == "sh") ? shlex(s) : (lang == "py") ? pylex(s) : xlex(s)
                if (head && !(ln == 1 && s ~ /^#!/)) {
                    if (s ~ ("^[[:space:]]*" mark)) { if (!hlen++) hstart = ln } else head = 0
                }
                # A TEMPORARY marker opens its comment; the two comment lines under it may be its own.
                if (t ~ /^[[:space:]]*TEMPORARY \(/) temp = 3
                else if (t == "" || s !~ ("^[[:space:]]*" mark)) temp = 0
                if (temp) { temp--; return }
            }
            if (!added || t == "" || (mode == "diff" && unsure)) return
            gsub(/`+[^`]*`+/, "", t)
            low = tolower(t)
            # One match against every rule at once: a regex that changes at each test is compiled at each.
            if (mode == "diff") { if (lang == "md") { if (low !~ blkm) return } else if (low !~ blkc) return }
            else if (lang == "md") { if (low !~ allm) return } else if (low !~ allc) return
            sc = (lang == "md") ? "m" : "c"; kinds = ""; split("", did)
            for (i = 1; i <= nr; i++) {
                if (!index(rw[i], sc) || (mode == "diff" && !index(rw[i], "b")) || (rl[i] in did)) continue
                if ((index(rw[i], "s") ? t : low) !~ rr[i]) continue
                did[rl[i]]
                if (mode == "diff") kinds = kinds (kinds == "" ? "" : "; ") rl[i]
                else { if (!(rl[i] in got)) order[++no] = rl[i]; got[rl[i]] = got[rl[i]] "    " ln ":" s "\n" }
            }
            if (kinds != "") { htxt[++nh] = strip(s); hrow[nh] = file ":" ln ": [" kinds "] " htxt[nh] }
        }
        mode == "diff" {
            if (old > 0 || new > 0) {
                c = substr($0, 1, 1)
                if (c == "\\") next
                if (c == "-") { old--; gone[strip(substr($0, 2))]; next }
                if (c == "+") { new--; read_line(substr($0, 2), 1); next }
                old--; new--; read_line(substr($0, 2), 0); next
            }
            if ($0 ~ /^[+][+][+] /) {
                p = substr($0, 5); sub(/[\t\r]+$/, "", p)
                if (sub(/^b\//, "", p)) begin_file(p); else { begin_file(""); lang = "" }
            } else if ($0 ~ /^@@ -/) {
                split($2, a, ","); old = (2 in a) ? a[2] + 0 : 1
                split($3, a, ","); new = (2 in a) ? a[2] + 0 : 1
                ln = substr(a[1], 2) - 1
            }
            next
        }
        { read_line($0, 1) }
        END {
            if (mode == "diff") {
                # A hit whose text the diff also removes is a move or a new indent, not new writing.
                for (i = 1; i <= nh; i++) if (!(htxt[i] in gone)) { print hrow[i]; nb++ }
                if (!nb) exit 0
                printf "comment-style: refused: %d added comment line%s history (a copied or imported file counts as added). Move each story to the commit message and keep what the code does and why. A line that tells none passes with its literal date, number, duration or issue reference in backticks, or reworded.\n", nb, nb == 1 ? " tells" : "s tell"
                exit 1
            }
            for (i = 1; i <= no; i++) printf "  [%s]\n%s", order[i], got[order[i]]
            if (hlen > cap) printf "  [header over %d lines: what it does, its usage and its output contract, nothing else]\n    %d: %d lines\n", cap, hstart, hlen
        }'
}

# replaying: a merge, cherry-pick, revert or rebase step is being concluded. Read from .git itself
# where the current directory holds it, as it does for a commit hook: each git call is a process,
# and a hook pays it on every commit. A rebase is known by its state directory: git can leave
# REBASE_HEAD behind once the rebase is over.
replaying() {
    local g=.git l f
    if [[ -f $g ]]; then IFS= read -r l <"$g"; l="${l%$'\r'}"; g="${l#gitdir: }"; fi
    [[ -d $g ]] || g="$(git rev-parse --git-dir 2>/dev/null)" || return 1
    for f in MERGE_HEAD CHERRY_PICK_HEAD REVERT_HEAD; do [[ ! -f "$g/$f" ]] || return 0; done
    [[ -d "$g/rebase-merge" || -d "$g/rebase-apply" ]]
}

if [[ "${1:-}" == --staged ]]; then
    # A replayed commit brings lines its first writing was read for.
    replaying && exit 0
    # Deleted files are in the diff for the lines they give up to a move.
    git -c core.quotepath=false diff --cached --no-color --no-ext-diff --no-textconv -M -U1000000 \
        --src-prefix=a/ --dst-prefix=b/ --diff-filter=AMRD | story_scan diff
    exit
fi

file="${1:-}"
[[ -n "$file" && -f "$file" && -r "$file" ]] || { echo "usage: audit.sh <file> | --staged" >&2; exit 1; }

if [[ "$file" == *.md ]]; then
    story="$(story_scan file "$file" <"$file")"
    if [[ -n "$story" ]]; then printf '%s\n' "$story"; else echo "  clean: $file"; fi
    exit 0
fi

# Comment syntax by extension; an unknown extension gets every marker.
case "${file##*.}" in
    py)                            marks='#';     cblock=0; pydoc=1 ;;
    sh|bash|toml|yaml|yml|rb|conf) marks='#';     cblock=0; pydoc=0 ;;
    rs|c|h|cpp|go|java|js|mjs|cjs|ts|tsx|jsx|css|kt|swift|html)
                                   marks='//';    cblock=1; pydoc=0 ;;
    sql|lua|hs)                    marks='--';    cblock=0; pydoc=0 ;;
    *)                             marks='//|#|--'; cblock=1; pydoc=1 ;;
esac

# First line of test code: 1 for a test file, the first `#[cfg(test)]` in Rust, 0 for none.
base="${file##*/}"
case "/$file" in
    */tests/*|*/test/*|*/__tests__/*) tstart=1 ;;
    *) case "$base" in
           test_*.py|*_test.py|*_test.go|*_test.rs|*.test.[jt]s|*.test.[jt]sx|*.spec.[jt]s|*.spec.[jt]sx|*Test.java|*Test.kt|*Tests.cs|test.sh|tests.sh|*_test.sh|*_tests.sh)
               tstart=1 ;;
           *.rs) tstart="$(grep -n -m1 '#\[cfg(test)\]' "$file" | cut -d: -f1)"; tstart="${tstart:-0}" ;;
           *) tstart=0 ;;
       esac ;;
esac

# Prints comment lines as `n<TAB>kind<TAB>text`; kind is `own`, or `tail` for a trailing comment.
# A triple-quoted string that opens a line is a docstring; one opened after code (`LUA = """`) is data,
# so its lines (Lua's `#t`, `-- a note`) are no comments.
comment_lines() {
    awk -v marks="$marks" -v cblock="$cblock" -v pydoc="$pydoc" '
        BEGIN { OFS = "\t"; own_re = "^[[:space:]]*(" marks ")"; tail_re = "[[:space:]](" marks ")[[:space:]]" }
        { line = $0; n = pydoc ? gsub(/"""|'"'''"'/, "&", line) : 0 }
        str { if (n % 2) str = 0; next }
        block { print NR, "own", $0; if ($0 ~ /\*\/|-->/) block = 0; next }
        doc { print NR, "own", $0; if (n % 2) doc = 0; next }
        n % 2 && $0 !~ /^[[:space:]]*[rRuUbBfF]?[rRuUbBfF]?("""|'"'''"')/ { str = 1; next }
        n % 2 { doc = 1; print NR, "own", $0; next }
        n >= 2 && $0 ~ /^[[:space:]]*("""|'"'''"')/ { print NR, "own", $0; next }
        cblock && $0 ~ /^[[:space:]]*(\/\*|<!--)/ && $0 !~ /\*\/|-->/ { block = 1; print NR, "own", $0; next }
        cblock && $0 ~ /^[[:space:]]*(\/\*|\*|<!--)/ { print NR, "own", $0; next }
        $0 ~ own_re { print NR, "own", $0; next }
        $0 ~ tail_re { print NR, "tail", $0 }' "$file"
}
# comments [all|prod|test]: comment lines as `n:text`, TEMPORARY markers excluded. The text is all
# that follows the kind, not a field: a tab-indented line holds tabs of its own.
comments() {
    comment_lines | grep -v 'TEMPORARY (' \
        | awk -F'\t' -v scope="${1:-all}" -v t="$tstart" '
            scope == "all" || (scope == "test") == (t > 0 && $1 >= t) { n = $1; sub(/^[^\t]*\t[^\t]*\t/, ""); print n ":" $0 }'
}

# The history kinds are read first: a line one of them names is not named a second time under the
# `history` or `reference` kind. Their rows are printed after the other kinds.
story="$(story_scan file "$file" <"$file")"
named="$(awk '/^  \[header over/ { exit } /^    [0-9]+:/ { sub(/^ +/, ""); sub(/:.*/, ""); print }' <<<"$story" | sort -u | paste -sd'|' -)"

hits=0
report() {  # report <scope> <label> <extended-regex> [<regex of text that is never a hit>]
    local found nums
    if [[ -n "${4:-}" ]]; then
        nums="$(comments "$1" | sed -E "s/(^|[^A-Za-z0-9])($4)/\1/g" | grep -iE "$3" | cut -d: -f1 | paste -sd'|' -)"
        found=""; [[ -z "$nums" ]] || found="$(comments "$1" | grep -E "^($nums):")"
    else
        found="$(comments "$1" | grep -iE "$3")"
    fi
    [[ -z "$named" || ( "$2" != history:* && "$2" != reference:* ) ]] || found="$(grep -vE "^($named):" <<<"$found")"
    [[ -n "$found" ]] || return 0
    hits=$((hits + 1))
    printf '  [%s]\n' "$2"
    sed 's/^/    /' <<<"$found"
}

# A regression test may say what used to go wrong; production code may not.
report prod "history: the commit message holds it" \
       '\b(previously|used to|originally|no longer|anymore|refactor(ed|ing)?|migrated|legacy|was (changed|replaced|removed|moved|renamed|added))\b'

report all "deliberation: give the reason in a line; decisions.md holds the rest" \
       '\b(we (chose|decided|considered|picked|went with|debated)|decided to|chose (to|this)|trade-?offs?|alternatives? (were|we)|considered (using|switching)|in favou?r of)\b'

report all "reference: git history or an issue holds it" \
       '(#[0-9]+\b|\b[A-Z]{2,}-[0-9]+\b|\bPR ?#?[0-9]+|\b(issue|ticket) ?#?[0-9]+|\bauthor\b|\bwritten by\b|\b20[0-9]{2}-[0-9]{2}-[0-9]{2}\b)' \
       '(UTF|UCS|ISO|SHA|CP)-[0-9]+'

report all "TODO without an issue: file it, or use the project's TEMPORARY marker" \
       '\b(TODO|FIXME|XXX|HACK)\b'

report all "narrates the next line: delete it, or rename the thing" \
       '(//|#|--)[[:space:]]*(increment|decrement|initiali[sz]e|instantiate|loop over|iterate over|call the|return the|set the|get the|add one|create a|now we|then we)\b'

report test "test comment restates what it checks: let the name say it, keep only why this case" \
       '(//|#|--|\*|""")[[:space:]]*(tests? (that|whether|if)|checks? (that|whether|if)|verif(y|ies) (that|whether)|ensures? that|asserts? that|makes? sure)\b'

report all "count that rots: say each, every" \
       '\b(two|three|four|five|six|seven|eight|nine|ten|both|all [a-z]+) (of the|supported|possible|required|cases|callers|places|steps|fields|kinds|modes|backends|strategies)\b'

report all "state of the world: say what it is for" \
       '(currently|for now|will be (replaced|removed|rewritten)|temporary until|\bnew (code|version|behaviou?r)\b|\bold (code|version|behaviou?r)\b)'

report all "pointer to a document the reader can't open: state the fact" \
       '(see|per|cf\.?|as agreed in) [A-Za-z0-9_./-]+\.(md|txt|docx|xlsx|pdf)|\bdesign doc\b|\bsection [0-9]'

report all "looks like commented-out code" \
       '(//|#|--)[[:space:]]{0,2}([A-Za-z_][A-Za-z0-9_.]*\(.*\)[[:space:]]*;?[[:space:]]*$|(if|for|while|return|def|fn|func|function|let|var|const|import|print|echo)\b[[:space:]]*[({"'"'"'a-z_]|[A-Za-z_][A-Za-z0-9_.]*[[:space:]]*[-+*/]?=[^=])'

if [[ -n "$story" ]]; then hits=$((hits + 1)); printf '%s\n' "$story"; fi

# Docstrings over one line, except a file's header: runs of `///` or `//!` (a `//!` run that opens
# the file is its module header), and multi-line `"""`.
long_docs="$(awk -v pydoc="$pydoc" '
    !first && NF { first = NR }
    /^[[:space:]]*\/\/[\/!]/ { if (!run) { start = NR; hdr = (start == first && $0 ~ /\/\/!/) } run++; next }
    { if (run > 1 && !hdr) print start": "run" lines"; run = 0 }
    {
        n = pydoc ? gsub(/"""/, "&") : 0
        if (data) { if (n % 2) data = 0; next }
        if (!inside && n == 1 && $0 !~ /^[[:space:]]*[rRuUbBfF]?[rRuUbBfF]?"""/) { data = 1; code = 1; next }
        if (!inside && n == 1) { inside = 1; dstart = NR; header = !code; next }
        if (inside && n >= 1) { if (NR - dstart > 1 && !header) print dstart": "(NR - dstart + 1)" lines"; inside = 0 }
    }
    !inside && $0 !~ /^[[:space:]]*(#|$)/ && $0 !~ /"""/ { code = 1 }
    END { if (run > 1 && !hdr) print start": "run" lines" }' "$file")"
if [[ -n "$long_docs" ]]; then
    hits=$((hits + 1))
    echo "  [docstring over one line: right for a public API; otherwise cut it to one line]"
    sed 's/^/    /' <<<"$long_docs"
fi

total="$(grep -cvE '^[[:space:]]*$' "$file")"
own="$(comment_lines | grep -c $'\town\t')"
(( total > 0 )) && echo "  density: $(( 100 * own / total ))% of non-blank lines are comments ($own of $total)"

[[ $hits -eq 0 ]] && echo "  clean: $file"
exit 0
