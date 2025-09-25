# Teide Invoice Manager - Инструкции по настройке

## Обзор

Teide Invoice Manager - это современное веб-приложение для управления счетами, разработанное специально для фрилансеров и иммигрантов в Польше. Приложение поддерживает интернационализацию, мультивалютность, интеграцию с KSeF (польская система электронных счетов), онлайн-платежи и множество других функций.

## Архитектура системы

Приложение построено на следующих технологиях:

- **Frontend**: React 18 + Vite + Tailwind CSS
- **Backend**: Supabase (PostgreSQL + Auth + Storage)
- **Интернационализация**: react-i18next
- **Платежи**: Stripe + PayPal
- **Email**: Resend API
- **PWA**: Service Worker + Web App Manifest
- **Аналитика**: Recharts для визуализации данных

## Предварительные требования

Перед началом настройки убедитесь, что у вас есть:

1. Аккаунт Supabase (бесплатный план подойдет для начала)
2. Аккаунт Stripe для обработки платежей (тестовый режим)
3. Аккаунт Resend для отправки email-уведомлений
4. Node.js версии 18 или выше
5. Git для клонирования репозитория

## Настройка Supabase

### Создание проекта

1. Перейдите на [supabase.com](https://supabase.com) и войдите в свой аккаунт
2. Нажмите "New Project" и выберите организацию
3. Заполните данные проекта:
   - **Name**: teide-invoice-manager
   - **Database Password**: создайте надежный пароль
   - **Region**: выберите ближайший регион (Europe West для Польши)
4. Нажмите "Create new project" и дождитесь завершения настройки

### Получение API ключей

После создания проекта:

1. Перейдите в раздел "Settings" → "API"
2. Скопируйте следующие значения:
   - **Project URL**: `https://your-project-ref.supabase.co`
   - **anon public key**: начинается с `eyJhbGciOiJIUzI1NiIsInR5cCI6IkpXVCJ9...`

### Создание таблиц базы данных

Выполните следующие SQL-запросы в SQL Editor Supabase:

```sql
-- Создание таблицы профилей продавцов
CREATE TABLE seller_profile (
    id UUID DEFAULT gen_random_uuid() PRIMARY KEY,
    user_id UUID REFERENCES auth.users(id) ON DELETE CASCADE,
    company_name TEXT NOT NULL,
    nip TEXT,
    address TEXT,
    email TEXT,
    phone TEXT,
    bank_account TEXT,
    logo_url TEXT,
    color_theme JSONB DEFAULT '{"primary": "#4f46e5", "secondary": "#6b7280"}',
    created_at TIMESTAMP WITH TIME ZONE DEFAULT NOW(),
    updated_at TIMESTAMP WITH TIME ZONE DEFAULT NOW()
);

-- Создание таблицы клиентов
CREATE TABLE clients (
    id UUID DEFAULT gen_random_uuid() PRIMARY KEY,
    user_id UUID REFERENCES auth.users(id) ON DELETE CASCADE,
    name TEXT NOT NULL,
    email TEXT,
    phone TEXT,
    address TEXT,
    nip TEXT,
    language TEXT DEFAULT 'pl',
    currency TEXT DEFAULT 'PLN',
    notes TEXT,
    tags TEXT[],
    created_at TIMESTAMP WITH TIME ZONE DEFAULT NOW(),
    updated_at TIMESTAMP WITH TIME ZONE DEFAULT NOW()
);

-- Создание таблицы счетов
CREATE TABLE invoices (
    id UUID DEFAULT gen_random_uuid() PRIMARY KEY,
    user_id UUID REFERENCES auth.users(id) ON DELETE CASCADE,
    client_id UUID REFERENCES clients(id) ON DELETE CASCADE,
    number TEXT NOT NULL,
    date DATE NOT NULL,
    due_date DATE NOT NULL,
    items JSONB NOT NULL DEFAULT '[]',
    subtotal DECIMAL(10,2) DEFAULT 0,
    tax_amount DECIMAL(10,2) DEFAULT 0,
    total DECIMAL(10,2) NOT NULL,
    currency TEXT DEFAULT 'PLN',
    language TEXT DEFAULT 'pl',
    status TEXT DEFAULT 'pending' CHECK (status IN ('pending', 'paid', 'overdue', 'cancelled')),
    payment_link TEXT,
    ksef_identifier TEXT,
    ksef_status TEXT,
    is_recurring BOOLEAN DEFAULT FALSE,
    recurring_interval TEXT CHECK (recurring_interval IN ('weekly', 'monthly', 'quarterly', 'yearly')),
    next_recurring_date DATE,
    created_at TIMESTAMP WITH TIME ZONE DEFAULT NOW(),
    updated_at TIMESTAMP WITH TIME ZONE DEFAULT NOW(),
    paid_date DATE
);

-- Создание таблицы платежей
CREATE TABLE payments (
    id UUID DEFAULT gen_random_uuid() PRIMARY KEY,
    user_id UUID REFERENCES auth.users(id) ON DELETE CASCADE,
    invoice_id UUID REFERENCES invoices(id) ON DELETE CASCADE,
    amount DECIMAL(10,2) NOT NULL,
    currency TEXT DEFAULT 'PLN',
    method TEXT NOT NULL,
    transaction_id TEXT,
    status TEXT DEFAULT 'pending' CHECK (status IN ('pending', 'completed', 'failed', 'refunded')),
    payment_date TIMESTAMP WITH TIME ZONE DEFAULT NOW(),
    created_at TIMESTAMP WITH TIME ZONE DEFAULT NOW()
);

-- Создание таблицы учета времени
CREATE TABLE time_entries (
    id UUID DEFAULT gen_random_uuid() PRIMARY KEY,
    user_id UUID REFERENCES auth.users(id) ON DELETE CASCADE,
    client_id UUID REFERENCES clients(id) ON DELETE CASCADE,
    description TEXT NOT NULL,
    hours DECIMAL(5,2) NOT NULL,
    rate DECIMAL(10,2) NOT NULL,
    total DECIMAL(10,2) GENERATED ALWAYS AS (hours * rate) STORED,
    currency TEXT DEFAULT 'PLN',
    date DATE NOT NULL,
    billable BOOLEAN DEFAULT TRUE,
    invoiced BOOLEAN DEFAULT FALSE,
    invoice_id UUID REFERENCES invoices(id) ON DELETE SET NULL,
    created_at TIMESTAMP WITH TIME ZONE DEFAULT NOW()
);

-- Создание таблицы расходов
CREATE TABLE expenses (
    id UUID DEFAULT gen_random_uuid() PRIMARY KEY,
    user_id UUID REFERENCES auth.users(id) ON DELETE CASCADE,
    client_id UUID REFERENCES clients(id) ON DELETE SET NULL,
    description TEXT NOT NULL,
    amount DECIMAL(10,2) NOT NULL,
    currency TEXT DEFAULT 'PLN',
    category TEXT NOT NULL,
    date DATE NOT NULL,
    billable BOOLEAN DEFAULT FALSE,
    invoiced BOOLEAN DEFAULT FALSE,
    invoice_id UUID REFERENCES invoices(id) ON DELETE SET NULL,
    receipt_url TEXT,
    created_at TIMESTAMP WITH TIME ZONE DEFAULT NOW()
);

-- Создание индексов для оптимизации производительности
CREATE INDEX idx_clients_user_id ON clients(user_id);
CREATE INDEX idx_invoices_user_id ON invoices(user_id);
CREATE INDEX idx_invoices_client_id ON invoices(client_id);
CREATE INDEX idx_invoices_status ON invoices(status);
CREATE INDEX idx_invoices_date ON invoices(date);
CREATE INDEX idx_payments_invoice_id ON payments(invoice_id);
CREATE INDEX idx_time_entries_user_id ON time_entries(user_id);
CREATE INDEX idx_time_entries_client_id ON time_entries(client_id);
CREATE INDEX idx_expenses_user_id ON expenses(user_id);

-- Настройка Row Level Security (RLS)
ALTER TABLE seller_profile ENABLE ROW LEVEL SECURITY;
ALTER TABLE clients ENABLE ROW LEVEL SECURITY;
ALTER TABLE invoices ENABLE ROW LEVEL SECURITY;
ALTER TABLE payments ENABLE ROW LEVEL SECURITY;
ALTER TABLE time_entries ENABLE ROW LEVEL SECURITY;
ALTER TABLE expenses ENABLE ROW LEVEL SECURITY;

-- Политики безопасности для seller_profile
CREATE POLICY "Users can view own seller profile" ON seller_profile
    FOR SELECT USING (auth.uid() = user_id);
CREATE POLICY "Users can insert own seller profile" ON seller_profile
    FOR INSERT WITH CHECK (auth.uid() = user_id);
CREATE POLICY "Users can update own seller profile" ON seller_profile
    FOR UPDATE USING (auth.uid() = user_id);

-- Политики безопасности для clients
CREATE POLICY "Users can view own clients" ON clients
    FOR SELECT USING (auth.uid() = user_id);
CREATE POLICY "Users can insert own clients" ON clients
    FOR INSERT WITH CHECK (auth.uid() = user_id);
CREATE POLICY "Users can update own clients" ON clients
    FOR UPDATE USING (auth.uid() = user_id);
CREATE POLICY "Users can delete own clients" ON clients
    FOR DELETE USING (auth.uid() = user_id);

-- Политики безопасности для invoices
CREATE POLICY "Users can view own invoices" ON invoices
    FOR SELECT USING (auth.uid() = user_id);
CREATE POLICY "Users can insert own invoices" ON invoices
    FOR INSERT WITH CHECK (auth.uid() = user_id);
CREATE POLICY "Users can update own invoices" ON invoices
    FOR UPDATE USING (auth.uid() = user_id);
CREATE POLICY "Users can delete own invoices" ON invoices
    FOR DELETE USING (auth.uid() = user_id);

-- Политики безопасности для payments
CREATE POLICY "Users can view own payments" ON payments
    FOR SELECT USING (auth.uid() = user_id);
CREATE POLICY "Users can insert own payments" ON payments
    FOR INSERT WITH CHECK (auth.uid() = user_id);

-- Политики безопасности для time_entries
CREATE POLICY "Users can manage own time entries" ON time_entries
    FOR ALL USING (auth.uid() = user_id);

-- Политики безопасности для expenses
CREATE POLICY "Users can manage own expenses" ON expenses
    FOR ALL USING (auth.uid() = user_id);
```

### Настройка Storage для загрузки файлов

1. Перейдите в раздел "Storage" в панели Supabase
2. Создайте новый bucket с именем "invoices"
3. Настройте политики доступа:

```sql
-- Политика для загрузки файлов
CREATE POLICY "Users can upload own files" ON storage.objects
    FOR INSERT WITH CHECK (bucket_id = 'invoices' AND auth.uid()::text = (storage.foldername(name))[1]);

-- Политика для просмотра файлов
CREATE POLICY "Users can view own files" ON storage.objects
    FOR SELECT USING (bucket_id = 'invoices' AND auth.uid()::text = (storage.foldername(name))[1]);
```

## Настройка Stripe для платежей

### Создание аккаунта Stripe

1. Перейдите на [stripe.com](https://stripe.com) и создайте аккаунт
2. Подтвердите email и заполните базовую информацию о компании
3. Перейдите в Dashboard

### Получение API ключей

1. В Dashboard перейдите в "Developers" → "API keys"
2. Скопируйте **Publishable key** (начинается с `pk_test_`)
3. Скопируйте **Secret key** (начинается с `sk_test_`)

### Настройка веб-хуков

1. Перейдите в "Developers" → "Webhooks"
2. Нажмите "Add endpoint"
3. Введите URL: `https://your-domain.com/api/stripe-webhook`
4. Выберите события:
   - `payment_intent.succeeded`
   - `payment_intent.payment_failed`
   - `invoice.payment_succeeded`
5. Скопируйте **Webhook signing secret**

## Настройка Resend для email-уведомлений

### Создание аккаунта

1. Перейдите на [resend.com](https://resend.com) и создайте аккаунт
2. Подтвердите email адрес

### Получение API ключа

1. В Dashboard перейдите в "API Keys"
2. Нажмите "Create API Key"
3. Введите название (например, "Teide Invoice Manager")
4. Выберите права доступа: "Sending access"
5. Скопируйте созданный API ключ (начинается с `re_`)

### Настройка домена (опционально)

Для продакшена рекомендуется настроить собственный домен:

1. Перейдите в "Domains"
2. Нажмите "Add Domain"
3. Введите ваш домен (например, `mail.yourdomain.com`)
4. Добавьте DNS записи согласно инструкциям Resend

## Настройка KSeF интеграции

### Получение доступа к KSeF

KSeF (Krajowy System e-Faktur) - это польская система электронных счетов. Для интеграции необходимо:

1. Зарегистрироваться на [ksef.mf.gov.pl](https://ksef.mf.gov.pl)
2. Получить квалифицированный электронный сертификат
3. Настроить авторизацию через сертификат

### Тестовая среда

Для разработки используйте тестовую среду:
- **URL**: `https://ksef-test.mf.gov.pl/api`
- **Документация**: доступна на официальном сайте Ministerstwa Finansów

### Настройка сертификата

1. Получите тестовый сертификат от удостоверяющего центра
2. Конвертируйте сертификат в формат PEM
3. Сохраните приватный ключ в безопасном месте
4. Настройте переменные окружения для сертификата

## Установка и запуск приложения

### Клонирование репозитория

```bash
git clone <repository-url>
cd teide-invoice-manager
```

### Установка зависимостей

```bash
npm install
```

### Настройка переменных окружения

Создайте файл `.env` на основе `.env.example`:

```bash
cp .env.example .env
```

Заполните переменные окружения:

```env
# Supabase Configuration
VITE_SUPABASE_URL=https://your-project-ref.supabase.co
VITE_SUPABASE_ANON_KEY=your_supabase_anon_key

# Stripe Configuration
VITE_STRIPE_PUBLISHABLE_KEY=pk_test_your_stripe_publishable_key

# PayPal Configuration (опционально)
VITE_PAYPAL_CLIENT_ID=your_paypal_client_id

# Resend API
VITE_RESEND_API_KEY=re_your_resend_api_key

# KSeF Integration
VITE_KSEF_API_URL=https://ksef-test.mf.gov.pl/api
VITE_KSEF_ENVIRONMENT=test

# Exchange Rate API (опционально)
VITE_EXCHANGE_RATE_API_KEY=your_exchange_rate_api_key

# Application Configuration
VITE_APP_NAME="Teide Invoice Manager"
VITE_DEFAULT_CURRENCY=PLN
VITE_DEFAULT_LANGUAGE=pl
```

### Запуск в режиме разработки

```bash
npm run dev
```

Приложение будет доступно по адресу `http://localhost:5173`

### Сборка для продакшена

```bash
npm run build
```

Собранные файлы будут в папке `dist/`

## Развертывание

### Развертывание на Vercel

1. Установите Vercel CLI: `npm i -g vercel`
2. Войдите в аккаунт: `vercel login`
3. Разверните проект: `vercel --prod`
4. Настройте переменные окружения в панели Vercel

### Развертывание на Netlify

1. Подключите репозиторий к Netlify
2. Настройте команды сборки:
   - **Build command**: `npm run build`
   - **Publish directory**: `dist`
3. Добавьте переменные окружения в настройках сайта

### Настройка HTTPS

Для продакшена обязательно используйте HTTPS:

1. Получите SSL сертификат (Let's Encrypt или коммерческий)
2. Настройте редирект с HTTP на HTTPS
3. Обновите настройки CORS в Supabase

## Настройка серверных функций

### Supabase Edge Functions

Создайте Edge Functions для серверной логики:

```bash
# Установка Supabase CLI
npm install -g supabase

# Инициализация проекта
supabase init

# Создание функции для обработки платежей
supabase functions new stripe-webhook

# Создание функции для отправки email
supabase functions new send-email

# Создание функции для повторяющихся счетов
supabase functions new recurring-invoices
```

### Функция обработки Stripe веб-хуков

Создайте файл `supabase/functions/stripe-webhook/index.ts`:

```typescript
import { serve } from "https://deno.land/std@0.168.0/http/server.ts"
import { createClient } from 'https://esm.sh/@supabase/supabase-js@2'

const corsHeaders = {
  'Access-Control-Allow-Origin': '*',
  'Access-Control-Allow-Headers': 'authorization, x-client-info, apikey, content-type',
}

serve(async (req) => {
  if (req.method === 'OPTIONS') {
    return new Response('ok', { headers: corsHeaders })
  }

  try {
    const signature = req.headers.get('stripe-signature')
    const body = await req.text()
    
    // Verify webhook signature
    // Process payment events
    // Update invoice status in Supabase
    
    return new Response(JSON.stringify({ received: true }), {
      headers: { ...corsHeaders, 'Content-Type': 'application/json' },
      status: 200,
    })
  } catch (error) {
    return new Response(JSON.stringify({ error: error.message }), {
      headers: { ...corsHeaders, 'Content-Type': 'application/json' },
      status: 400,
    })
  }
})
```

### Функция отправки email

Создайте файл `supabase/functions/send-email/index.ts`:

```typescript
import { serve } from "https://deno.land/std@0.168.0/http/server.ts"

serve(async (req) => {
  const { to, subject, html } = await req.json()
  
  const response = await fetch('https://api.resend.com/emails', {
    method: 'POST',
    headers: {
      'Authorization': `Bearer ${Deno.env.get('RESEND_API_KEY')}`,
      'Content-Type': 'application/json',
    },
    body: JSON.stringify({
      from: 'noreply@yourdomain.com',
      to,
      subject,
      html,
    }),
  })
  
  const result = await response.json()
  
  return new Response(JSON.stringify(result), {
    headers: { 'Content-Type': 'application/json' },
  })
})
```

## Тестирование

### Модульные тесты

Установите зависимости для тестирования:

```bash
npm install --save-dev vitest @testing-library/react @testing-library/jest-dom
```

Создайте конфигурацию `vitest.config.js`:

```javascript
import { defineConfig } from 'vitest/config'
import react from '@vitejs/plugin-react'

export default defineConfig({
  plugins: [react()],
  test: {
    environment: 'jsdom',
    setupFiles: ['./src/test/setup.js'],
  },
})
```

### Интеграционные тесты

Создайте тесты для основных функций:

```javascript
// src/test/invoice.test.js
import { describe, it, expect } from 'vitest'
import { render, screen } from '@testing-library/react'
import InvoiceForm from '../components/InvoiceForm'

describe('InvoiceForm', () => {
  it('renders invoice form correctly', () => {
    render(<InvoiceForm />)
    expect(screen.getByText('Create Invoice')).toBeInTheDocument()
  })
})
```

### Запуск тестов

```bash
npm run test
```

## Мониторинг и аналитика

### Настройка Sentry для отслеживания ошибок

1. Создайте аккаунт на [sentry.io](https://sentry.io)
2. Создайте новый проект для React
3. Установите Sentry SDK:

```bash
npm install @sentry/react @sentry/tracing
```

4. Настройте Sentry в `main.jsx`:

```javascript
import * as Sentry from "@sentry/react"

Sentry.init({
  dsn: "YOUR_SENTRY_DSN",
  integrations: [
    new Sentry.BrowserTracing(),
  ],
  tracesSampleRate: 1.0,
})
```

### Настройка Google Analytics (опционально)

1. Создайте аккаунт Google Analytics
2. Получите Measurement ID
3. Добавьте скрипт в `index.html`

## Безопасность

### Настройка Content Security Policy

Добавьте CSP заголовки в `index.html`:

```html
<meta http-equiv="Content-Security-Policy" content="
  default-src 'self';
  script-src 'self' 'unsafe-inline' https://js.stripe.com;
  style-src 'self' 'unsafe-inline';
  img-src 'self' data: https:;
  connect-src 'self' https://api.stripe.com https://*.supabase.co;
">
```

### Настройка CORS

В Supabase настройте CORS для вашего домена:

1. Перейдите в "Settings" → "API"
2. Добавьте ваш домен в "CORS origins"

### Регулярные обновления

Регулярно обновляйте зависимости:

```bash
npm audit
npm update
```

## Резервное копирование

### Автоматическое резервное копирование Supabase

Supabase автоматически создает резервные копии, но для критически важных данных настройте дополнительное резервное копирование:

1. Используйте `pg_dump` для экспорта данных
2. Настройте регулярные задачи cron
3. Сохраняйте копии в облачном хранилище

### Резервное копирование файлов

Настройте синхронизацию Storage bucket с внешним хранилищем (AWS S3, Google Cloud Storage).

## Поддержка и обслуживание

### Мониторинг производительности

1. Используйте Supabase Dashboard для мониторинга базы данных
2. Настройте алерты для критических метрик
3. Регулярно анализируйте логи приложения

### Обновления и миграции

1. Создавайте миграции для изменений схемы БД
2. Тестируйте обновления в staging среде
3. Планируйте окна обслуживания для критических обновлений

### Техническая поддержка

Для получения поддержки:

1. Проверьте документацию и FAQ
2. Обратитесь к сообществу разработчиков
3. Создайте issue в репозитории проекта

## Заключение

Следуя этим инструкциям, вы сможете полностью настроить и развернуть Teide Invoice Manager. Приложение предоставляет все необходимые функции для профессионального управления счетами, включая интеграцию с польской системой KSeF, поддержку множественных валют и языков, а также современные возможности PWA.

Для получения дополнительной помощи обращайтесь к документации используемых сервисов или создавайте issues в репозитории проекта.

