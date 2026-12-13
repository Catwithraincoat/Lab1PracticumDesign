#!/usr/bin/env bash
# Поиск строк по ключевому слову с учётом регистра.
set -euo pipefail

if [[ $# != 2 || -z ${2:-} ]]; then
    echo "Использование: $0 лог-файл ключевое_слово" >&2
    exit 1
fi

log=$1
keyword=$2
if [[ ! -f "$log" || ! -r "$log" ]]; then
    echo "Невозможно прочитать лог-файл: $log" >&2
    exit 1
fi

matches="${log}.matches.txt"
count_file="${log}.count.txt"
if [[ "$matches" -ef "$log" || "$count_file" -ef "$log" || "$matches" -ef "$count_file" ]]; then
    echo "Лог и оба выходных файла должны быть разными файлами." >&2
    exit 1
fi

# -F ищет буквальный текст. Код 1 означает, что совпадений нет.
{ grep -aF -- "$keyword" || [[ $? == 1 ]]; } < "$log" > "$matches"
count=$(wc -l < "$matches")
echo "$count" > "$count_file"

printf 'Найдено строк: %s\nФайл со строками: %s\nФайл с количеством: %s\n' \
    "$count" "$matches" "$count_file"
