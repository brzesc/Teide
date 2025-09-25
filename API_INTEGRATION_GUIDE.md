# API Integration Guide - Teide Invoice Manager

## Обзор интеграций

Teide Invoice Manager интегрируется с несколькими внешними сервисами для обеспечения полной функциональности. Данное руководство содержит подробные инструкции по настройке каждой интеграции.

## 1. Supabase Integration

### Настройка проекта Supabase

#### Шаг 1: Создание проекта
1. Перейдите на [supabase.com](https://supabase.com)
2. Нажмите "Start your project" → "New Project"
3. Выберите организацию или создайте новую
4. Заполните данные проекта:
   - **Project name**: `teide-invoice-manager`
   - **Database Password**: создайте надежный пароль (сохраните его!)
   - **Region**: `Europe West (Ireland)` для пользователей из Европы
5. Нажмите "Create new project"

#### Шаг 2: Получение API ключей
После создания проекта (обычно 2-3 минуты):
1. Перейдите в "Settings" → "API"
2. Скопируйте следующие значения:
   - **Project URL**: `https://xxxxx.supabase.co`
   - **anon public key**: длинная строка, начинающаяся с `eyJhbGciOiJIUzI1NiI...`
   - **service_role secret**: для серверных операций (храните в безопасности!)

#### Шаг 3: Настройка базы данных
1. Перейдите в "SQL Editor"
2. Выполните SQL-скрипт из файла `DATABASE_MIGRATIONS.sql`
3. Проверьте, что все таблицы созданы в разделе "Table Editor"

#### Шаг 4: Настройка аутентификации
1. Перейдите в "Authentication" → "Settings"
2. Настройте следующие параметры:
   - **Site URL**: `http://localhost:5173` (для разработки)
   - **Redirect URLs**: добавьте URL вашего продакшн домена
3. Включите провайдеров аутентификации по необходимости (Google, GitHub и т.д.)

#### Шаг 5: Настройка Storage
1. Перейдите в "Storage"
2. Создайте bucket с именем `invoices`
3. Настройте политики доступа:
```sql
-- Политика для загрузки файлов
CREATE POLICY "Users can upload own files" ON storage.objects
FOR INSERT WITH CHECK (
  bucket_id = 'invoices' AND 
  auth.uid()::text = (storage.foldername(name))[1]
);

-- Политика для просмотра файлов  
CREATE POLICY "Users can view own files" ON storage.objects
FOR SELECT USING (
  bucket_id = 'invoices' AND 
  auth.uid()::text = (storage.foldername(name))[1]
);
```

### Обновление кода приложения
В файле `.env` добавьте полученные ключи:
```env
VITE_SUPABASE_URL=https://xxxxx.supabase.co
VITE_SUPABASE_ANON_KEY=eyJhbGciOiJIUzI1NiI...
```

## 2. Stripe Integration (Платежи)

### Настройка аккаунта Stripe

#### Шаг 1: Создание аккаунта
1. Перейдите на [stripe.com](https://stripe.com)
2. Нажмите "Start now" и создайте аккаунт
3. Подтвердите email и заполните информацию о бизнесе
4. Выберите страну: **Poland** для соответствия местному законодательству

#### Шаг 2: Получение API ключей
1. В Dashboard перейдите в "Developers" → "API keys"
2. Скопируйте ключи для тестирования:
   - **Publishable key**: `pk_test_...` (для фронтенда)
   - **Secret key**: `sk_test_...` (для бэкенда, храните в безопасности!)

#### Шаг 3: Настройка веб-хуков
1. Перейдите в "Developers" → "Webhooks"
2. Нажмите "Add endpoint"
3. Введите URL: `https://your-domain.com/api/stripe-webhook`
4. Выберите события для отслеживания:
   - `payment_intent.succeeded`
   - `payment_intent.payment_failed`
   - `payment_intent.canceled`
   - `charge.dispute.created`
5. Скопируйте **Webhook signing secret**: `whsec_...`

#### Шаг 4: Настройка продуктов и цен
1. Перейдите в "Products" → "Add product"
2. Создайте продукт "Invoice Payment"
3. Настройте динамическое ценообразование

### Создание Supabase Edge Function для Stripe

Создайте файл `supabase/functions/stripe-webhook/index.ts`:

```typescript
import { serve } from "https://deno.land/std@0.168.0/http/server.ts"
import { createClient } from 'https://esm.sh/@supabase/supabase-js@2'
import Stripe from 'https://esm.sh/stripe@14.21.0'

const stripe = new Stripe(Deno.env.get('STRIPE_SECRET_KEY') || '', {
  apiVersion: '2023-10-16',
})

const supabase = createClient(
  Deno.env.get('SUPABASE_URL') ?? '',
  Deno.env.get('SUPABASE_SERVICE_ROLE_KEY') ?? ''
)

const corsHeaders = {
  'Access-Control-Allow-Origin': '*',
  'Access-Control-Allow-Headers': 'authorization, x-client-info, apikey, content-type',
}

serve(async (req) => {
  if (req.method === 'OPTIONS') {
    return new Response('ok', { headers: corsHeaders })
  }

  try {
    const body = await req.text()
    const signature = req.headers.get('stripe-signature')
    
    if (!signature) {
      throw new Error('No signature provided')
    }

    const event = stripe.webhooks.constructEvent(
      body,
      signature,
      Deno.env.get('STRIPE_WEBHOOK_SECRET') || ''
    )

    console.log('Received event:', event.type)

    switch (event.type) {
      case 'payment_intent.succeeded':
        const paymentIntent = event.data.object as Stripe.PaymentIntent
        
        // Update invoice status
        const { error } = await supabase
          .from('invoices')
          .update({ 
            status: 'paid',
            paid_date: new Date().toISOString().split('T')[0]
          })
          .eq('id', paymentIntent.metadata.invoice_id)

        if (error) {
          console.error('Error updating invoice:', error)
          throw error
        }

        // Create payment record
        await supabase
          .from('payments')
          .insert({
            invoice_id: paymentIntent.metadata.invoice_id,
            amount: paymentIntent.amount / 100, // Convert from cents
            currency: paymentIntent.currency.toUpperCase(),
            method: 'stripe',
            transaction_id: paymentIntent.id,
            status: 'completed',
            payment_date: new Date().toISOString()
          })

        break

      case 'payment_intent.payment_failed':
        console.log('Payment failed:', event.data.object)
        break

      default:
        console.log(`Unhandled event type ${event.type}`)
    }

    return new Response(JSON.stringify({ received: true }), {
      headers: { ...corsHeaders, 'Content-Type': 'application/json' },
      status: 200,
    })
  } catch (error) {
    console.error('Webhook error:', error)
    return new Response(JSON.stringify({ error: error.message }), {
      headers: { ...corsHeaders, 'Content-Type': 'application/json' },
      status: 400,
    })
  }
})
```

### Развертывание Edge Function
```bash
# Установите Supabase CLI
npm install -g supabase

# Войдите в аккаунт
supabase login

# Свяжите проект
supabase link --project-ref your-project-ref

# Разверните функцию
supabase functions deploy stripe-webhook

# Установите переменные окружения
supabase secrets set STRIPE_SECRET_KEY=sk_test_...
supabase secrets set STRIPE_WEBHOOK_SECRET=whsec_...
```

### Обновление кода приложения
В файле `.env`:
```env
VITE_STRIPE_PUBLISHABLE_KEY=pk_test_...
```

В коде создания платежа:
```javascript
// utils/paymentIntegration.js
export const createPaymentIntent = async (invoice) => {
  const response = await fetch(`${supabaseUrl}/functions/v1/create-payment-intent`, {
    method: 'POST',
    headers: {
      'Authorization': `Bearer ${supabaseAnonKey}`,
      'Content-Type': 'application/json',
    },
    body: JSON.stringify({
      amount: Math.round(invoice.total * 100), // В центах
      currency: invoice.currency.toLowerCase(),
      invoice_id: invoice.id,
    }),
  })
  
  return await response.json()
}
```

## 3. Resend Integration (Email уведомления)

### Настройка аккаунта Resend

#### Шаг 1: Создание аккаунта
1. Перейдите на [resend.com](https://resend.com)
2. Нажмите "Get Started" и создайте аккаунт
3. Подтвердите email адрес

#### Шаг 2: Получение API ключа
1. В Dashboard перейдите в "API Keys"
2. Нажмите "Create API Key"
3. Введите название: `Teide Invoice Manager`
4. Выберите права: "Sending access"
5. Скопируйте созданный ключ: `re_...`

#### Шаг 3: Настройка домена (для продакшена)
1. Перейдите в "Domains"
2. Нажмите "Add Domain"
3. Введите домен: `mail.yourdomain.com`
4. Добавьте DNS записи согласно инструкциям:
   - **MX**: `feedback-smtp.eu-west-1.amazonses.com`
   - **TXT (SPF)**: `v=spf1 include:amazonses.com ~all`
   - **CNAME (DKIM)**: предоставляется Resend

### Создание Edge Function для отправки email

Создайте файл `supabase/functions/send-email/index.ts`:

```typescript
import { serve } from "https://deno.land/std@0.168.0/http/server.ts"

const RESEND_API_KEY = Deno.env.get('RESEND_API_KEY')

const corsHeaders = {
  'Access-Control-Allow-Origin': '*',
  'Access-Control-Allow-Headers': 'authorization, x-client-info, apikey, content-type',
}

serve(async (req) => {
  if (req.method === 'OPTIONS') {
    return new Response('ok', { headers: corsHeaders })
  }

  try {
    const { to, subject, html, invoice_id, type } = await req.json()

    const response = await fetch('https://api.resend.com/emails', {
      method: 'POST',
      headers: {
        'Authorization': `Bearer ${RESEND_API_KEY}`,
        'Content-Type': 'application/json',
      },
      body: JSON.stringify({
        from: 'Teide Invoice Manager <noreply@yourdomain.com>',
        to: [to],
        subject,
        html,
        tags: [
          { name: 'category', value: 'invoice' },
          { name: 'invoice_id', value: invoice_id },
          { name: 'type', value: type }
        ]
      }),
    })

    if (!response.ok) {
      const error = await response.text()
      throw new Error(`Resend API error: ${error}`)
    }

    const result = await response.json()

    return new Response(JSON.stringify(result), {
      headers: { ...corsHeaders, 'Content-Type': 'application/json' },
      status: 200,
    })
  } catch (error) {
    console.error('Email sending error:', error)
    return new Response(JSON.stringify({ error: error.message }), {
      headers: { ...corsHeaders, 'Content-Type': 'application/json' },
      status: 400,
    })
  }
})
```

### Развертывание и настройка
```bash
# Разверните функцию
supabase functions deploy send-email

# Установите API ключ
supabase secrets set RESEND_API_KEY=re_...
```

### Обновление кода приложения
В файле `.env`:
```env
VITE_RESEND_API_KEY=re_...
```

## 4. KSeF Integration (Польская система e-faktur)

### Получение доступа к KSeF

#### Шаг 1: Регистрация в системе
1. Перейдите на [ksef.mf.gov.pl](https://ksef.mf.gov.pl)
2. Зарегистрируйтесь как налогоплательщик
3. Получите доступ к тестовой среде

#### Шаг 2: Получение сертификата
Для работы с KSeF требуется квалифицированный электронный сертификат:
1. Обратитесь к удостоверяющему центру (например, Certum, KIR)
2. Получите сертификат для физического или юридического лица
3. Установите сертификат в браузере

#### Шаг 3: Настройка тестовой среды
- **Test API URL**: `https://ksef-test.mf.gov.pl/api`
- **Production API URL**: `https://ksef.mf.gov.pl/api`

### Создание Edge Function для KSeF

Создайте файл `supabase/functions/ksef-integration/index.ts`:

```typescript
import { serve } from "https://deno.land/std@0.168.0/http/server.ts"

const KSEF_API_URL = Deno.env.get('KSEF_API_URL') || 'https://ksef-test.mf.gov.pl/api'

const corsHeaders = {
  'Access-Control-Allow-Origin': '*',
  'Access-Control-Allow-Headers': 'authorization, x-client-info, apikey, content-type',
}

serve(async (req) => {
  if (req.method === 'OPTIONS') {
    return new Response('ok', { headers: corsHeaders })
  }

  try {
    const { action, data } = await req.json()

    switch (action) {
      case 'generate_xml':
        const xml = generateKsefXML(data.invoice, data.seller, data.client)
        return new Response(JSON.stringify({ xml }), {
          headers: { ...corsHeaders, 'Content-Type': 'application/json' },
        })

      case 'send_invoice':
        // Здесь будет логика отправки в KSeF
        // Требует настройки сертификата и авторизации
        throw new Error('KSeF API integration requires certificate setup')

      default:
        throw new Error('Unknown action')
    }
  } catch (error) {
    return new Response(JSON.stringify({ error: error.message }), {
      headers: { ...corsHeaders, 'Content-Type': 'application/json' },
      status: 400,
    })
  }
})

function generateKsefXML(invoice: any, seller: any, client: any): string {
  // Генерация XML в формате FA(3)
  return `<?xml version="1.0" encoding="UTF-8"?>
<Faktura xmlns="http://crd.gov.pl/wzor/2023/06/29/12648/">
  <Naglowek>
    <KodFormularza kodSystemowy="FA (3)" wersjaSchemy="1-0E">FA</KodFormularza>
    <WariantFormularza>3</WariantFormularza>
    <DataWytworzeniaJPK>${new Date().toISOString().split('T')[0]}</DataWytworzeniaJPK>
    <NazwaSystemu>Teide Invoice Manager</NazwaSystemu>
  </Naglowek>
  <!-- Остальная структура XML -->
</Faktura>`
}
```

### Обновление кода приложения
В файле `.env`:
```env
VITE_KSEF_API_URL=https://ksef-test.mf.gov.pl/api
VITE_KSEF_ENVIRONMENT=test
```

## 5. Exchange Rate API (Курсы валют)

### Настройка ExchangeRate-API

#### Шаг 1: Получение API ключа
1. Перейдите на [exchangerate-api.com](https://exchangerate-api.com)
2. Зарегистрируйтесь для получения бесплатного ключа
3. Скопируйте API ключ

#### Шаг 2: Создание функции обновления курсов

Создайте файл `supabase/functions/update-exchange-rates/index.ts`:

```typescript
import { serve } from "https://deno.land/std@0.168.0/http/server.ts"
import { createClient } from 'https://esm.sh/@supabase/supabase-js@2'

const supabase = createClient(
  Deno.env.get('SUPABASE_URL') ?? '',
  Deno.env.get('SUPABASE_SERVICE_ROLE_KEY') ?? ''
)

const EXCHANGE_API_KEY = Deno.env.get('EXCHANGE_RATE_API_KEY')

serve(async (req) => {
  try {
    const baseCurrencies = ['PLN', 'EUR', 'USD', 'GBP']
    
    for (const baseCurrency of baseCurrencies) {
      const response = await fetch(
        `https://v6.exchangerate-api.com/v6/${EXCHANGE_API_KEY}/latest/${baseCurrency}`
      )
      
      if (!response.ok) {
        throw new Error(`Failed to fetch rates for ${baseCurrency}`)
      }
      
      const data = await response.json()
      
      // Сохранение курсов в базу данных
      for (const [targetCurrency, rate] of Object.entries(data.conversion_rates)) {
        await supabase
          .from('exchange_rates')
          .upsert({
            base_currency: baseCurrency,
            target_currency: targetCurrency,
            rate: rate,
            date: new Date().toISOString().split('T')[0],
            source: 'exchangerate-api'
          })
      }
    }

    return new Response(JSON.stringify({ success: true }), {
      headers: { 'Content-Type': 'application/json' },
    })
  } catch (error) {
    return new Response(JSON.stringify({ error: error.message }), {
      status: 500,
      headers: { 'Content-Type': 'application/json' },
    })
  }
})
```

#### Шаг 3: Настройка cron задачи
В Supabase создайте cron задачу для ежедневного обновления курсов:

```sql
-- Создание cron задачи (требует расширение pg_cron)
SELECT cron.schedule(
  'update-exchange-rates',
  '0 9 * * *', -- Каждый день в 9:00
  'SELECT net.http_post(
    url := ''https://your-project.supabase.co/functions/v1/update-exchange-rates'',
    headers := ''{"Authorization": "Bearer your-service-role-key"}''::jsonb
  );'
);
```

### Обновление кода приложения
В файле `.env`:
```env
VITE_EXCHANGE_RATE_API_KEY=your_api_key
```

## 6. PayPal Integration (Альтернативный платежный провайдер)

### Настройка PayPal

#### Шаг 1: Создание приложения
1. Перейдите на [developer.paypal.com](https://developer.paypal.com)
2. Войдите в аккаунт или создайте новый
3. Перейдите в "My Apps & Credentials"
4. Нажмите "Create App"
5. Выберите тип: "Merchant"
6. Получите Client ID и Client Secret

#### Шаг 2: Создание Edge Function

Создайте файл `supabase/functions/paypal-integration/index.ts`:

```typescript
import { serve } from "https://deno.land/std@0.168.0/http/server.ts"

const PAYPAL_CLIENT_ID = Deno.env.get('PAYPAL_CLIENT_ID')
const PAYPAL_CLIENT_SECRET = Deno.env.get('PAYPAL_CLIENT_SECRET')
const PAYPAL_BASE_URL = 'https://api-m.sandbox.paypal.com' // Для тестирования

async function getPayPalAccessToken() {
  const response = await fetch(`${PAYPAL_BASE_URL}/v1/oauth2/token`, {
    method: 'POST',
    headers: {
      'Accept': 'application/json',
      'Accept-Language': 'en_US',
      'Authorization': `Basic ${btoa(`${PAYPAL_CLIENT_ID}:${PAYPAL_CLIENT_SECRET}`)}`,
      'Content-Type': 'application/x-www-form-urlencoded'
    },
    body: 'grant_type=client_credentials'
  })
  
  const data = await response.json()
  return data.access_token
}

serve(async (req) => {
  try {
    const { action, data } = await req.json()
    
    switch (action) {
      case 'create_payment':
        const accessToken = await getPayPalAccessToken()
        
        const paymentResponse = await fetch(`${PAYPAL_BASE_URL}/v2/checkout/orders`, {
          method: 'POST',
          headers: {
            'Content-Type': 'application/json',
            'Authorization': `Bearer ${accessToken}`,
          },
          body: JSON.stringify({
            intent: 'CAPTURE',
            purchase_units: [{
              amount: {
                currency_code: data.currency,
                value: data.amount.toString()
              },
              description: `Invoice ${data.invoice_number}`
            }],
            application_context: {
              return_url: data.return_url,
              cancel_url: data.cancel_url
            }
          })
        })
        
        const payment = await paymentResponse.json()
        return new Response(JSON.stringify(payment), {
          headers: { 'Content-Type': 'application/json' },
        })
        
      default:
        throw new Error('Unknown action')
    }
  } catch (error) {
    return new Response(JSON.stringify({ error: error.message }), {
      status: 400,
      headers: { 'Content-Type': 'application/json' },
    })
  }
})
```

### Обновление кода приложения
В файле `.env`:
```env
VITE_PAYPAL_CLIENT_ID=your_paypal_client_id
```

## 7. Настройка переменных окружения

### Полный файл .env
```env
# Supabase Configuration
VITE_SUPABASE_URL=https://xxxxx.supabase.co
VITE_SUPABASE_ANON_KEY=eyJhbGciOiJIUzI1NiI...

# Stripe Configuration
VITE_STRIPE_PUBLISHABLE_KEY=pk_test_...

# PayPal Configuration
VITE_PAYPAL_CLIENT_ID=your_paypal_client_id

# Resend API
VITE_RESEND_API_KEY=re_...

# KSeF Integration
VITE_KSEF_API_URL=https://ksef-test.mf.gov.pl/api
VITE_KSEF_ENVIRONMENT=test

# Exchange Rate API
VITE_EXCHANGE_RATE_API_KEY=your_exchange_rate_api_key

# Application Configuration
VITE_APP_NAME="Teide Invoice Manager"
VITE_APP_VERSION="1.0.0"
VITE_DEFAULT_CURRENCY=PLN
VITE_DEFAULT_LANGUAGE=pl

# Development Configuration
VITE_DEBUG_MODE=false
VITE_MOCK_DATA=false
```

### Переменные для Supabase Edge Functions
```bash
# Установка секретов для Edge Functions
supabase secrets set STRIPE_SECRET_KEY=sk_test_...
supabase secrets set STRIPE_WEBHOOK_SECRET=whsec_...
supabase secrets set RESEND_API_KEY=re_...
supabase secrets set PAYPAL_CLIENT_ID=your_client_id
supabase secrets set PAYPAL_CLIENT_SECRET=your_client_secret
supabase secrets set EXCHANGE_RATE_API_KEY=your_api_key
```

## 8. Тестирование интеграций

### Тестирование Stripe
```javascript
// Тестовые карты Stripe
const testCards = {
  success: '4242424242424242',
  declined: '4000000000000002',
  requiresAuth: '4000002500003155'
}
```

### Тестирование Resend
```javascript
// Отправка тестового email
const testEmail = {
  to: 'test@example.com',
  subject: 'Test Invoice',
  html: '<h1>Test Email</h1>'
}
```

### Тестирование KSeF
Используйте тестовую среду KSeF с тестовыми данными налогоплательщика.

## 9. Мониторинг и логирование

### Настройка логирования в Supabase
```sql
-- Создание таблицы для логов API
CREATE TABLE api_logs (
  id UUID DEFAULT gen_random_uuid() PRIMARY KEY,
  service TEXT NOT NULL,
  endpoint TEXT NOT NULL,
  method TEXT NOT NULL,
  status_code INTEGER,
  response_time_ms INTEGER,
  error_message TEXT,
  created_at TIMESTAMP WITH TIME ZONE DEFAULT NOW()
);
```

### Мониторинг через Supabase Dashboard
1. Перейдите в "Logs" для просмотра логов Edge Functions
2. Настройте алерты для критических ошибок
3. Мониторьте использование API квот

## 10. Безопасность

### Защита API ключей
- Никогда не коммитьте `.env` файлы в репозиторий
- Используйте разные ключи для разработки и продакшена
- Регулярно ротируйте API ключи
- Настройте ограничения по IP для критических API

### Валидация данных
```javascript
// Пример валидации для Stripe
const validatePaymentData = (data) => {
  if (!data.amount || data.amount <= 0) {
    throw new Error('Invalid amount')
  }
  if (!data.currency || !['PLN', 'EUR', 'USD'].includes(data.currency)) {
    throw new Error('Invalid currency')
  }
}
```

## Заключение

После выполнения всех шагов данного руководства у вас будет полностью функциональная система с интеграциями всех необходимых сервисов. Регулярно проверяйте статус интеграций и обновляйте API ключи согласно политикам безопасности каждого сервиса.

Для получения дополнительной помощи обращайтесь к документации каждого сервиса или создавайте issues в репозитории проекта.

