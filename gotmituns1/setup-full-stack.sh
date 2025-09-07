#!/bin/bash

# 🚀 Автоматизированный скрипт настройки Full-Stack приложения
# Версия: 1.0
# Описание: Автоматическая настройка и связывание фронтенда с бекендом

set -e  # Остановка при ошибке

# Цвета для вывода
RED='\033[0;31m'
GREEN='\033[0;32m'
YELLOW='\033[1;33m'
BLUE='\033[0;34m'
NC='\033[0m' # No Color

# Функции для вывода
print_info() {
    echo -e "${BLUE}ℹ️  $1${NC}"
}

print_success() {
    echo -e "${GREEN}✅ $1${NC}"
}

print_warning() {
    echo -e "${YELLOW}⚠️  $1${NC}"
}

print_error() {
    echo -e "${RED}❌ $1${NC}"
}

print_header() {
    echo -e "${BLUE}"
    echo "=================================="
    echo "$1"
    echo "=================================="
    echo -e "${NC}"
}

# Проверка системных требований
check_requirements() {
    print_header "Проверка системных требований"
    
    # Проверка Docker
    if ! command -v docker &> /dev/null; then
        print_error "Docker не найден. Установите Docker для продолжения."
        print_info "Ссылка: https://docs.docker.com/get-docker/"
        exit 1
    fi
    print_success "Docker найден"
    
    # Проверка Docker Compose
    if ! command -v docker-compose &> /dev/null; then
        print_error "Docker Compose не найден. Установите Docker Compose для продолжения."
        exit 1
    fi
    print_success "Docker Compose найден"
    
    # Проверка Node.js (опционально)
    if command -v node &> /dev/null; then
        print_success "Node.js найден: $(node --version)"
    else
        print_warning "Node.js не найден. Некоторые функции могут быть недоступны."
    fi
    
    # Проверка Go (опционально)
    if command -v go &> /dev/null; then
        print_success "Go найден: $(go version | cut -d' ' -f3)"
    else
        print_warning "Go не найден. Go бекенд будет недоступен."
    fi
}

# Создание файла окружения
create_env_file() {
    print_header "Настройка переменных окружения"
    
    if [ -f ".env" ]; then
        print_warning "Файл .env уже существует"
        read -p "Перезаписать? (y/N): " -n 1 -r
        echo
        if [[ ! $REPLY =~ ^[Yy]$ ]]; then
            print_info "Пропускаем создание .env файла"
            return
        fi
    fi
    
    # Генерация случайных паролей
    DB_PASSWORD=$(openssl rand -base64 32 | tr -d "=+/" | cut -c1-16)
    JWT_SECRET=$(openssl rand -base64 64 | tr -d "=+/" | cut -c1-32)
    
    cat > .env << EOF
# Автоматически сгенерированный файл окружения
# Дата создания: $(date)

# База данных
DATABASE_URL=postgres://srecha:${DB_PASSWORD}@localhost:5432/srecha_invoice?sslmode=disable
POSTGRES_DB=srecha_invoice
POSTGRES_USER=srecha
POSTGRES_PASSWORD=${DB_PASSWORD}

# JWT
JWT_SECRET=${JWT_SECRET}
JWT_EXPIRES_IN=7d

# Сервер
NODE_ENV=development
PORT=3000

# CORS - URL фронтенда (измените на ваш фронтенд URL)
FRONTEND_URL=http://localhost:8080

# Rate Limiting
RATE_LIMIT_WINDOW_MS=900000
RATE_LIMIT_MAX_REQUESTS=100

# Дополнительные настройки
TZ=Europe/Moscow
UPLOAD_MAX_SIZE=10mb
LOG_LEVEL=info
EOF
    
    print_success "Файл .env создан с безопасными паролями"
    print_warning "ВАЖНО: Сохраните пароли в безопасном месте!"
    print_info "Пароль БД: ${DB_PASSWORD}"
    print_info "JWT Secret: ${JWT_SECRET}"
}

# Выбор типа бекенда
choose_backend() {
    print_header "Выбор типа бекенда"
    
    echo "Выберите бекенд для запуска:"
    echo "1) Go бекенд (рекомендуется)"
    echo "2) Node.js бекенд"
    echo "3) Оба бекенда"
    
    read -p "Ваш выбор (1-3): " -n 1 -r
    echo
    
    case $REPLY in
        1)
            BACKEND_TYPE="go"
            print_info "Выбран Go бекенд"
            ;;
        2)
            BACKEND_TYPE="nodejs"
            print_info "Выбран Node.js бекенд"
            ;;
        3)
            BACKEND_TYPE="both"
            print_info "Выбраны оба бекенда"
            ;;
        *)
            print_warning "Неверный выбор, использую Go бекенд по умолчанию"
            BACKEND_TYPE="go"
            ;;
    esac
}

# Настройка базы данных
setup_database() {
    print_header "Настройка базы данных"
    
    # Остановка существующих контейнеров
    docker stop srecha-postgres 2>/dev/null || true
    docker rm srecha-postgres 2>/dev/null || true
    
    # Запуск PostgreSQL
    print_info "Запуск PostgreSQL контейнера..."
    docker run --name srecha-postgres \
        -e POSTGRES_DB=srecha_invoice \
        -e POSTGRES_USER=srecha \
        -e POSTGRES_PASSWORD="$(grep POSTGRES_PASSWORD .env | cut -d'=' -f2)" \
        -p 5432:5432 \
        -d postgres:15-alpine
    
    # Ожидание запуска базы данных
    print_info "Ожидание запуска базы данных..."
    sleep 10
    
    # Проверка подключения
    max_attempts=30
    attempt=1
    while [ $attempt -le $max_attempts ]; do
        if docker exec srecha-postgres pg_isready -U srecha -d srecha_invoice >/dev/null 2>&1; then
            print_success "База данных готова к работе"
            break
        fi
        print_info "Попытка $attempt/$max_attempts..."
        sleep 2
        ((attempt++))
    done
    
    if [ $attempt -gt $max_attempts ]; then
        print_error "Не удалось подключиться к базе данных"
        exit 1
    fi
}

# Настройка Go бекенда
setup_go_backend() {
    print_header "Настройка Go бекенда"
    
    if ! command -v go &> /dev/null; then
        print_error "Go не найден. Установите Go для продолжения."
        print_info "Инструкции в файле INSTALL_GO.md"
        return 1
    fi
    
    # Установка зависимостей
    print_info "Установка Go зависимостей..."
    go mod tidy
    
    # Генерация Swagger документации
    if command -v swag &> /dev/null; then
        print_info "Генерация Swagger документации..."
        swag init --output ./docs --parseDependency
    else
        print_warning "swag не найден. Устанавливаю..."
        go install github.com/swaggo/swag/cmd/swag@latest
        if command -v swag &> /dev/null; then
            swag init --output ./docs --parseDependency
        else
            print_warning "Не удалось установить swag. Swagger документация недоступна."
        fi
    fi
    
    print_success "Go бекенд настроен"
}

# Настройка Node.js бекенда
setup_nodejs_backend() {
    print_header "Настройка Node.js бекенда"
    
    if ! command -v npm &> /dev/null; then
        print_error "npm не найден. Установите Node.js для продолжения."
        return 1
    fi
    
    # Установка зависимостей
    print_info "Установка npm зависимостей..."
    npm install
    
    print_success "Node.js бекенд настроен"
}

# Запуск миграций
run_migrations() {
    print_header "Запуск миграций базы данных"
    
    if [ -f "migrations/migrate.js" ] && command -v node &> /dev/null; then
        print_info "Запуск миграций..."
        node migrations/migrate.js
        print_success "Миграции выполнены"
    else
        print_warning "Миграции недоступны. Запустите их вручную позже."
    fi
}

# Создание директорий
create_directories() {
    print_header "Создание необходимых директорий"
    
    mkdir -p uploads
    mkdir -p logs
    mkdir -p ssl
    
    print_success "Директории созданы"
}

# Настройка фронтенда
setup_frontend_config() {
    print_header "Создание конфигурации для фронтенда"
    
    # Создание примера конфигурации API для фронтенда
    mkdir -p frontend-config
    
    # Vue.js конфигурация
    cat > frontend-config/api-vue.js << 'EOF'
// Конфигурация API для Vue.js приложения
import axios from 'axios';

const API_BASE_URL = process.env.VUE_APP_API_URL || 'http://localhost:3000/api';

export const apiConfig = {
  baseURL: API_BASE_URL,
  timeout: 10000,
  headers: {
    'Content-Type': 'application/json',
  }
};

const api = axios.create(apiConfig);

// Request interceptor
api.interceptors.request.use(
  (config) => {
    const token = localStorage.getItem('auth_token');
    if (token) {
      config.headers.Authorization = `Bearer ${token}`;
    }
    return config;
  },
  (error) => Promise.reject(error)
);

// Response interceptor
api.interceptors.response.use(
  (response) => response,
  (error) => {
    if (error.response?.status === 401) {
      localStorage.removeItem('auth_token');
      window.location.href = '/login';
    }
    return Promise.reject(error);
  }
);

export default api;
EOF

    # React конфигурация
    cat > frontend-config/api-react.js << 'EOF'
// Конфигурация API для React приложения
import axios from 'axios';

const API_BASE_URL = process.env.REACT_APP_API_URL || 'http://localhost:3000/api';

export const apiConfig = {
  baseURL: API_BASE_URL,
  timeout: 10000,
  headers: {
    'Content-Type': 'application/json',
  }
};

const api = axios.create(apiConfig);

// Request interceptor
api.interceptors.request.use(
  (config) => {
    const token = localStorage.getItem('auth_token');
    if (token) {
      config.headers.Authorization = `Bearer ${token}`;
    }
    return config;
  },
  (error) => Promise.reject(error)
);

// Response interceptor
api.interceptors.response.use(
  (response) => response,
  (error) => {
    if (error.response?.status === 401) {
      localStorage.removeItem('auth_token');
      window.location.href = '/login';
    }
    return Promise.reject(error);
  }
);

export default api;
EOF

    # Переменные окружения для фронтенда
    cat > frontend-config/.env.local.example << 'EOF'
# Переменные окружения для фронтенда
# Скопируйте этот файл как .env.local в корень вашего фронтенд проекта

# Vue.js
VUE_APP_API_URL=http://localhost:3000/api
VUE_APP_UPLOAD_URL=http://localhost:3000/uploads

# React
REACT_APP_API_URL=http://localhost:3000/api
REACT_APP_UPLOAD_URL=http://localhost:3000/uploads

# Angular
API_URL=http://localhost:3000/api
UPLOAD_URL=http://localhost:3000/uploads
EOF

    print_success "Конфигурация фронтенда создана в папке frontend-config/"
    print_info "Скопируйте нужные файлы в ваш фронтенд проект"
}

# Запуск бекенда
start_backend() {
    print_header "Запуск бекенда"
    
    case $BACKEND_TYPE in
        "go")
            print_info "Запуск Go бекенда..."
            if command -v go &> /dev/null; then
                print_info "Go бекенд запускается на порту 3000..."
                print_info "Для остановки используйте Ctrl+C"
                print_info "Swagger: http://localhost:3000/swagger/index.html"
                print_info "Health check: http://localhost:3000/health"
                go run main.go
            else
                print_error "Go не найден. Используйте Docker или установите Go."
            fi
            ;;
        "nodejs")
            print_info "Запуск Node.js бекенда..."
            if command -v npm &> /dev/null; then
                print_info "Node.js бекенд запускается на порту 3000..."
                print_info "Для остановки используйте Ctrl+C"
                print_info "Health check: http://localhost:3000/health"
                npm run dev
            else
                print_error "npm не найден. Используйте Docker или установите Node.js."
            fi
            ;;
        "both")
            print_info "Запуск обоих бекендов через Docker..."
            docker-compose -f docker-compose.go.yml up -d
            print_success "Go бекенд запущен в контейнере"
            print_info "Swagger: http://localhost:3000/swagger/index.html"
            print_info "Health check: http://localhost:3000/health"
            ;;
    esac
}

# Создание контрольных скриптов
create_control_scripts() {
    print_header "Создание контрольных скриптов"
    
    # Скрипт запуска
    cat > start-backend.sh << 'EOF'
#!/bin/bash
# Скрипт запуска бекенда

echo "🚀 Запуск Srecha Invoice Backend..."

# Проверка .env файла
if [ ! -f ".env" ]; then
    echo "❌ Файл .env не найден. Запустите setup-full-stack.sh"
    exit 1
fi

# Проверка базы данных
if ! docker ps | grep -q srecha-postgres; then
    echo "🐘 Запуск PostgreSQL..."
    docker start srecha-postgres || {
        echo "❌ Не удалось запустить PostgreSQL. Запустите setup-full-stack.sh"
        exit 1
    }
fi

# Ожидание БД
sleep 3

# Выбор бекенда
if [ "$1" == "go" ] && command -v go &> /dev/null; then
    echo "🔷 Запуск Go бекенда..."
    go run main.go
elif [ "$1" == "node" ] && command -v npm &> /dev/null; then
    echo "🟢 Запуск Node.js бекенда..."
    npm run dev
elif command -v go &> /dev/null; then
    echo "🔷 Запуск Go бекенда (по умолчанию)..."
    go run main.go
elif command -v npm &> /dev/null; then
    echo "🟢 Запуск Node.js бекенда..."
    npm run dev
else
    echo "❌ Ни Go, ни Node.js не найдены"
    exit 1
fi
EOF

    # Скрипт остановки
    cat > stop-backend.sh << 'EOF'
#!/bin/bash
# Скрипт остановки бекенда

echo "🛑 Остановка Srecha Invoice Backend..."

# Остановка процессов
pkill -f "go run main.go" 2>/dev/null || true
pkill -f "node server.js" 2>/dev/null || true
pkill -f "npm run dev" 2>/dev/null || true

# Остановка Docker контейнеров
docker stop srecha-postgres 2>/dev/null || true
docker-compose down 2>/dev/null || true
docker-compose -f docker-compose.go.yml down 2>/dev/null || true

echo "✅ Все сервисы остановлены"
EOF

    # Скрипт статуса
    cat > status.sh << 'EOF'
#!/bin/bash
# Скрипт проверки статуса

echo "📊 Статус Srecha Invoice Backend"
echo "================================"

# Проверка базы данных
if docker ps | grep -q srecha-postgres; then
    echo "🐘 PostgreSQL: ✅ Работает"
else
    echo "🐘 PostgreSQL: ❌ Остановлен"
fi

# Проверка бекенда
if curl -s http://localhost:3000/health >/dev/null 2>&1; then
    echo "🚀 Backend: ✅ Работает (http://localhost:3000)"
    echo "📊 Health: $(curl -s http://localhost:3000/health | jq -r .status 2>/dev/null || echo 'OK')"
else
    echo "🚀 Backend: ❌ Недоступен"
fi

# Проверка Swagger (для Go)
if curl -s http://localhost:3000/swagger/index.html >/dev/null 2>&1; then
    echo "📚 Swagger: ✅ http://localhost:3000/swagger/index.html"
else
    echo "📚 Swagger: ❌ Недоступен"
fi

echo ""
echo "🔗 Полезные ссылки:"
echo "   Health Check: http://localhost:3000/health"
echo "   API Base: http://localhost:3000/api"
echo "   Swagger: http://localhost:3000/swagger/index.html"
echo "   Uploads: http://localhost:3000/uploads"
EOF

    # Делаем скрипты исполняемыми
    chmod +x start-backend.sh stop-backend.sh status.sh
    
    print_success "Контрольные скрипты созданы:"
    print_info "  ./start-backend.sh - запуск бекенда"
    print_info "  ./stop-backend.sh - остановка всех сервисов"
    print_info "  ./status.sh - проверка статуса"
}

# Итоговая информация
show_summary() {
    print_header "🎉 Установка завершена!"
    
    echo -e "${GREEN}"
    echo "✅ База данных PostgreSQL запущена"
    echo "✅ Переменные окружения настроены"
    echo "✅ Бекенд готов к работе"
    echo "✅ Конфигурация фронтенда создана"
    echo -e "${NC}"
    
    echo -e "${BLUE}"
    echo "🔗 Доступные URL:"
    echo "   Backend API: http://localhost:3000/api"
    echo "   Health Check: http://localhost:3000/health"
    echo "   Swagger Docs: http://localhost:3000/swagger/index.html"
    echo "   File Uploads: http://localhost:3000/uploads"
    echo -e "${NC}"
    
    echo -e "${YELLOW}"
    echo "📋 Следующие шаги:"
    echo "1. Настройте ваш фронтенд проект используя файлы из frontend-config/"
    echo "2. Запустите бекенд: ./start-backend.sh"
    echo "3. Проверьте статус: ./status.sh"
    echo "4. Начните разработку!"
    echo -e "${NC}"
    
    echo -e "${BLUE}"
    echo "📚 Документация:"
    echo "   Полное руководство: FRONTEND_BACKEND_CONNECTION_GUIDE.md"
    echo "   API документация: http://localhost:3000/swagger/index.html"
    echo -e "${NC}"
}

# Обработка ошибок
cleanup() {
    print_error "Произошла ошибка. Очистка..."
    docker stop srecha-postgres 2>/dev/null || true
    exit 1
}

trap cleanup ERR

# Главная функция
main() {
    clear
    print_header "🚀 Srecha Invoice - Автоматическая настройка Full-Stack"
    
    echo "Этот скрипт автоматически настроит:"
    echo "• База данных PostgreSQL"
    echo "• Backend API (Go или Node.js)"
    echo "• Конфигурация для фронтенда"
    echo "• Переменные окружения"
    echo "• Контрольные скрипты"
    echo ""
    
    read -p "Продолжить? (Y/n): " -n 1 -r
    echo
    if [[ $REPLY =~ ^[Nn]$ ]]; then
        print_info "Установка отменена"
        exit 0
    fi
    
    check_requirements
    create_env_file
    choose_backend
    setup_database
    create_directories
    run_migrations
    
    case $BACKEND_TYPE in
        "go"|"both")
            setup_go_backend
            ;;
    esac
    
    case $BACKEND_TYPE in
        "nodejs"|"both")
            setup_nodejs_backend
            ;;
    esac
    
    setup_frontend_config
    create_control_scripts
    show_summary
    
    echo ""
    read -p "Запустить бекенд сейчас? (Y/n): " -n 1 -r
    echo
    if [[ ! $REPLY =~ ^[Nn]$ ]]; then
        start_backend
    else
        print_info "Для запуска бекенда используйте: ./start-backend.sh"
    fi
}

# Запуск
main "$@"
