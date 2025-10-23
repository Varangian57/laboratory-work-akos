#!/bin/bash

#Создаем и определяем переменные(пути), которые будут использованы в дальнейшем
PATH_TO_SCRIPT="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
MAIN_SCRIPT="$PATH_TO_SCRIPT/main.sh"
TEST_IMG="/tmp/test_disk.img"
TEST_MOUNT="$HOME/test_lab_mount"
PATH_TO_BACKUPS="$HOME/backup"

echo "Директория скриптов: $PATH_TO_SCRIPT"
echo "Основной скрипт: $MAIN_SCRIPT"

#Проверка на расположение мэйна и тестового скрипта в одной папке
if [ ! -f "$MAIN_SCRIPT" ]; then
    echo "Ошибка: не найден скрипт $MAIN_SCRIPT"
    echo "Убедитесь, что оба скрипта находятся в одной и той же папке!"
    exit 1
fi

#Функция очистки тестового окружения
cleanup() {
    echo "Запуск очистки тестового окружения"
    
    #Выходим из папки логов если мы в ней
    cd /tmp 2>/dev/null
    
    #Размонтируем виртуальный диск
    if mountpoint -q "$TEST_MOUNT" 2>/dev/null; then
        fusermount -u "$TEST_MOUNT" 2>/dev/null
        echo "Виртуальный диск размонтирован"
    fi
    
    #Удаляем временные файлы
    rm -rf "$TEST_MOUNT" 2>/dev/null
    rm -f "$TEST_IMG"
    rm -rf "$PATH_TO_BACKUPS"
    
    echo "Очистка завершена"
}

#Делаем очистку при выходе из скрипта
trap cleanup EXIT

#Создаем виртуальный диск через FUSE
echo "1. Создаем виртуальный диск 1GB..."
dd if=/dev/zero of="$TEST_IMG" bs=1M count=1024 status=none

echo "2. Форматируем диск в ext4 без предупреждений"
mkfs.ext4 -O ^has_journal -F "$TEST_IMG" > /dev/null 2>&1

echo "3. Монтируем виртуальный диск в user space через FUSE..."
mkdir -p "$TEST_MOUNT"

#Используем fuse2fs для монтирования без sudo-прав 
fuse2fs -o rw,fakeroot "$TEST_IMG" "$TEST_MOUNT" &
FUSE_PID=$!
sleep 2  #Даем время для монтирования

#Проверяем что диск успешно смонтирован
if ! mountpoint -q "$TEST_MOUNT"; then
    echo "Ошибка: не удалось смонтировать виртуальный диск через FUSE"
    exit 1
fi

echo "4. Виртуальный диск успешно смонтирован"

#Создаем папку с логами(на виртуальном диске)
PATH_TO_LOGS="$TEST_MOUNT/logs"
mkdir -p "$PATH_TO_LOGS"
echo "5. Папка логов готова: $PATH_TO_LOGS"

#Создаем папку с бэкапами
mkdir -p "$PATH_TO_BACKUPS"
echo "6. Папка бэкапов: $PATH_TO_BACKUPS"

#Функция, чтобы было удобно создавать тестовые случаи(файлы) по 3 параметрам: количество, размер, название(чтобы было удобно различать разные тесты между собой)
create_test_files() {
    local count=$1
    local size=$2
    local name=$3
    
    cd "$PATH_TO_LOGS" || exit 1
    for i in $(seq 1 $count); do
        dd if=/dev/urandom of="${name}_${i}.log" bs=1M count=$size status=none 2>/dev/null
    done
    echo "Создано: $count файлов по ${size}MB"
}

#Функция запуска теста
run_test() {
    local test_name="$1"
    local X="$2"
    
    echo ""
    echo "--- $test_name ---"
    "$MAIN_SCRIPT" "$PATH_TO_LOGS" "$PATH_TO_BACKUPS" "$X"
}

#Тест 1: мало больших файлов
echo "ТЕСТ 1: Мало больших файлов (600MB, X = 50%)"
create_test_files 3 200 "big"
run_test "Мало больших файлов" 50

#Тест 2: много маленьких файлов
echo ""
echo "ТЕСТ 2: Много маленьких файлов (500MB, X = 40%)"
rm -f "$PATH_TO_LOGS"/*
create_test_files 50 10 "small"
run_test "Много маленьких файлов" 40

#Тест 3: нормированный тест
echo ""
echo "ТЕСТ 3: Нормированный тест (500MB, X = 45%)"
rm -f "$PATH_TO_LOGS"/*
create_test_files 10 50 "normal"
run_test "Нормированный тест" 45

#Тест 4: один файл
echo ""
echo "ТЕСТ 4: Один файл (600MB, X = 55%)"
rm -f "$PATH_TO_LOGS"/*
create_test_files 1 600 "single"
run_test "Один файл" 55

#Тест 5: пустая папка
echo ""
echo "ТЕСТ 5: Пустая папка (0MB, X = 70%)"
rm -f "$PATH_TO_LOGS"/*
run_test "Пустая папка" 70

#Тест 6: LZMA сжатие
echo ""
echo "ТЕСТ 6: LZMA сжатие (500MB, X = 40%)"
rm -f "$PATH_TO_LOGS"/*
create_test_files 5 100 "lzma"
LAB1_MAX_COMPRESSION=1 run_test "LZMA сжатие" 40

#Выводим архивы
echo ""
echo "В результате работы скрипта получили архивы:"
ls -la "$PATH_TO_BACKUPS"/ 2>/dev/null || echo "В результате работы скрипта архивов нет"
