#!/bin/bash

#Проверка на 3 переменные с клавы
if [ $# -ne 3 ]; then
    echo "Использование: $0 <папка с логами> <папка для бэкапов> <порог в процентах>"
    exit 1
fi

PATH_TO_LOGS="$1"
PATH_TO_BACKUPS="$2"
X="$3"

#Проверка на существование папки с логами
if [ ! -d "$PATH_TO_LOGS" ]; then
    echo "Ошибка: переданная папка с логами не существует"
    exit 1
fi

if [ ! -d "$PATH_TO_BACKUPS" ]; then
    echo "Ошибка: переданная папка с бэкапами не существует"
    exit 1
fi

#Проверяем валидность X
if [ "$X" -lt 1 ] || [ "$X" -gt 100 ]; then
    echo "Ошибка: X должен принмать значения от 1 до 100"
    exit 1
fi

#Полный размер виртуального диска (мы выбрали 1GB = 1024MB)
FULL_SIZE_MB=1024
FULL_SIZE_BYTES=$((FULL_SIZE_MB * 1024 * 1024))

#Получаем текущий размер папки с логами(виртуального диска) в байтах
current_size_bytes=$(du -sb "$PATH_TO_LOGS" 2>/dev/null | cut -f1)
if [ -z "$current_size_bytes" ]; then
    current_size_bytes=0
fi

#Вычисляем заполнение папки с логами(виртуального диска) в процентах
current_percent=$((current_size_bytes * 100 / FULL_SIZE_BYTES))

echo "--- СТАТУС ---"
echo "Папка с логами: $PATH_TO_LOGS"
echo "Общий размер: ${FULL_SIZE_MB}MB"
echo "Использовано: $((current_size_bytes / 1024 / 1024))MB"
echo "Заполнение: $current_percent%"
echo "Порог: $X%"
echo "---------------"

#Проверяем нужно ли очищать папку
if [ "$current_percent" -le "$X" ]; then
    echo "Очистка не нужна"
    exit 0
fi

echo "Начинаем очистку..."
echo "Превышение порога на: $((current_percent - X))%"

#Переходим в папку с логами
cd "$PATH_TO_LOGS" || exit 1

#Получаем список самых старых файлов (отсортированных по времени изменения)
OLD_FILES=$(find . -maxdepth 1 -type f -name "*.log" -printf '%T@ %p\n' | sort -n | cut -d' ' -f2-)

if [ -z "$OLD_FILES" ]; then
    echo "Нет файлов для архивации"
    exit 0
fi

# Создаем архив с временной меткой(чтобы можно было различать получившиеся архивы)
timestamp=$(date +%Y%m%d_%H%M%S)

#Выбираем тип сжатия
if [ "$LAB1_MAX_COMPRESSION" = "1" ]; then
    archive_name="backup_${timestamp}.tar.xz"
    echo "Используем LZMA сжатие"
    COMPRESS_CMD="tar -cJf"
else
    archive_name="backup_${timestamp}.tar.gz"
    COMPRESS_CMD="tar -czf"
fi

#Архивируем файлы по одному, пока не достигнем порога
archived_count=0
temp_usage="$current_percent"

echo "Начинаем пошаговую архивацию..."

for file in $OLD_FILES; do
    # Получаем размер текущего файла
    file_size=$(stat -c%s "$file" 2>/dev/null || echo "0")
    
    # Архивируем текущий файл
    echo "Архивируем: $(basename "$file") (размер: $((file_size / 1024 / 1024))MB)"
    
    $COMPRESS_CMD "$PATH_TO_BACKUPS/$archive_name" "$file" 2>/dev/null
    
    if [ $? -eq 0 ]; then
        #Удаляем заархивированный файл
        rm "$file"
        echo "-Удален: $(basename "$file")-"
        
        #Обновляем счетчик архивов
        ((archived_count++))
        
        #Пересчитываем заполнение
        current_size_bytes=$((current_size_bytes - file_size))
        temp_usage=$((current_size_bytes * 100 / FULL_SIZE_BYTES))
        
        echo "Текущее заполнение: $temp_usage%"
        
        #Если достигли порога - выходим из цикла
        if [ "$temp_usage" -le "$X" ]; then
            echo "Достигнут порог в $X%"
            break
        else
            echo "Продолжаем архивацию..."
        fi
    else
        echo "Ошибка при архивации файла: $(basename "$file")"
        break
    fi
done

echo "Заархивировано файлов: $archived_count"
echo "Финальное заполнение: $temp_usage%"

if [ "$temp_usage" -gt "$X" ]; then
    echo "Не удалось достичь порога. Все доступные файлы заархивированы."
fi
