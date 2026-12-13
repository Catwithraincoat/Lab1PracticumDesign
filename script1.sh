#!/bin/bash

if [ "$#" -ne 3 ]; then
    echo "Ошибка: необходимо передать 3 аргумента"
    echo "Использование: $0 <repository_url> <branch_1> <branch_2>"
    exit 1
fi

REPO_URL="$1"
BRANCH_1="$2"
BRANCH_2="$3"

echo "Репозиторий: $REPO_URL"
echo "Ветка 1: $BRANCH_1"
echo "Ветка 2: $BRANCH_2"


SAFE_BRANCH_1="${BRANCH_1//\//_}" # заменяем слэши на подчеркивания для безопасного имени файла
SAFE_BRANCH_2="${BRANCH_2//\//_}"
REPORT_FILE="diff_report_${SAFE_BRANCH_1}_vs_${SAFE_BRANCH_2}.txt"

TEMP_DIR=$(mktemp -d)
trap 'rm -rf -- "$TEMP_DIR"' EXIT

echo "Клонирование репозитория..."
git clone --bare -- "$REPO_URL" "$TEMP_DIR/repo"

for BRANCH in "$BRANCH_1" "$BRANCH_2"; do
    if ! git -C "$TEMP_DIR/repo" show-ref \
        --verify --quiet "refs/heads/$BRANCH"; then

        echo "Ошибка: ветка $BRANCH не найдена"
        exit 1
    fi
done

git -C "$TEMP_DIR/repo" diff \
    --name-status \
    --no-renames \
    "refs/heads/$BRANCH_1" \
    "refs/heads/$BRANCH_2" \
    -- > "$TEMP_DIR/changes.txt"


{
    echo "Отчет о различиях между ветками"
    echo ""
    echo "================================"
    echo "Репозиторий:    $REPO_URL"
    echo "Ветка 1:        $BRANCH_1"
    echo "Ветка 2:        $BRANCH_2"
    echo "Дата генерации: $(date '+%Y-%m-%d %H:%M:%S')"
    echo "================================"
    echo ""
    echo "СПИСОК ИЗМЕНЕННЫХ ФАЙЛОВ:"

    awk '
        BEGIN {
            added = 0
            deleted = 0
            modified = 0
        }

        {
            if ($1 == "T") {
                sub(/^T/, "M")
            }

            print $0

            if ($1 == "A") added++
            if ($1 == "D") deleted++
            if ($1 == "M") modified++
        }

        END {
            if (NR == 0) {
                print "Различий между ветками нет"
            }

            print ""
            print "СТАТИСТИКА:"
            print "Всего измененных файлов: " NR
            print "Добавлено (A):    " added
            print "Удалено (D):      " deleted
            print "Изменено (M):     " modified
        }
    ' "$TEMP_DIR/changes.txt"

} > "$REPORT_FILE"

echo "Отчёт успешно сформирован: $REPORT_FILE"