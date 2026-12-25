write_fixture() {
    awk -v file="$1" '
        { print }
        !created && /^- CREATED:/ {
            created = 1
            n = split(file, parts, "/")
            at = $3
            sub(/\r$/, "", at)
            printf "- ACTION: {\"id\":\"%s\",\"action\":\"create\",\"statement\":\"%064d\",\"created\":{\"at\":\"%s\",\"actor\":\"tester\"}}%s\n", parts[n-1], 0, at, /\r$/ ? "\r" : ""
        }
    ' >"$1"
}
