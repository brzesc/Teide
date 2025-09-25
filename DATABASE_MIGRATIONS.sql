-- Database migrations for Teide Invoice Manager enhanced features
-- Execute these SQL commands in Supabase SQL Editor

-- Add new columns to existing tables for enhanced functionality

-- 1. Enhance clients table with new fields
ALTER TABLE clients 
ADD COLUMN IF NOT EXISTS language TEXT DEFAULT 'pl',
ADD COLUMN IF NOT EXISTS currency TEXT DEFAULT 'PLN',
ADD COLUMN IF NOT EXISTS notes TEXT,
ADD COLUMN IF NOT EXISTS tags TEXT[];

-- 2. Enhance invoices table with new fields
ALTER TABLE invoices 
ADD COLUMN IF NOT EXISTS language TEXT DEFAULT 'pl',
ADD COLUMN IF NOT EXISTS payment_link TEXT,
ADD COLUMN IF NOT EXISTS ksef_identifier TEXT,
ADD COLUMN IF NOT EXISTS ksef_status TEXT,
ADD COLUMN IF NOT EXISTS is_recurring BOOLEAN DEFAULT FALSE,
ADD COLUMN IF NOT EXISTS recurring_interval TEXT CHECK (recurring_interval IN ('weekly', 'monthly', 'quarterly', 'yearly')),
ADD COLUMN IF NOT EXISTS next_recurring_date DATE,
ADD COLUMN IF NOT EXISTS paid_date DATE;

-- 3. Enhance seller_profile table with customization options
ALTER TABLE seller_profile 
ADD COLUMN IF NOT EXISTS logo_url TEXT,
ADD COLUMN IF NOT EXISTS color_theme JSONB DEFAULT '{"primary": "#4f46e5", "secondary": "#6b7280"}';

-- 4. Create time_entries table if it doesn't exist
CREATE TABLE IF NOT EXISTS time_entries (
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

-- 5. Create expenses table if it doesn't exist
CREATE TABLE IF NOT EXISTS expenses (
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

-- 6. Create email_notifications table for tracking sent emails
CREATE TABLE IF NOT EXISTS email_notifications (
    id UUID DEFAULT gen_random_uuid() PRIMARY KEY,
    user_id UUID REFERENCES auth.users(id) ON DELETE CASCADE,
    invoice_id UUID REFERENCES invoices(id) ON DELETE CASCADE,
    recipient_email TEXT NOT NULL,
    subject TEXT NOT NULL,
    type TEXT NOT NULL CHECK (type IN ('new_invoice', 'reminder', 'overdue', 'payment_received')),
    sent_at TIMESTAMP WITH TIME ZONE DEFAULT NOW(),
    status TEXT DEFAULT 'sent' CHECK (status IN ('sent', 'delivered', 'failed', 'bounced')),
    external_id TEXT, -- ID from email service provider
    created_at TIMESTAMP WITH TIME ZONE DEFAULT NOW()
);

-- 7. Create recurring_schedules table for managing recurring invoices
CREATE TABLE IF NOT EXISTS recurring_schedules (
    id UUID DEFAULT gen_random_uuid() PRIMARY KEY,
    user_id UUID REFERENCES auth.users(id) ON DELETE CASCADE,
    template_invoice_id UUID REFERENCES invoices(id) ON DELETE CASCADE,
    client_id UUID REFERENCES clients(id) ON DELETE CASCADE,
    interval_type TEXT NOT NULL CHECK (interval_type IN ('weekly', 'monthly', 'quarterly', 'yearly')),
    interval_count INTEGER DEFAULT 1,
    next_date DATE NOT NULL,
    end_date DATE,
    is_active BOOLEAN DEFAULT TRUE,
    created_count INTEGER DEFAULT 0,
    max_count INTEGER, -- NULL for unlimited
    created_at TIMESTAMP WITH TIME ZONE DEFAULT NOW(),
    updated_at TIMESTAMP WITH TIME ZONE DEFAULT NOW()
);

-- 8. Create payment_links table for tracking payment links
CREATE TABLE IF NOT EXISTS payment_links (
    id UUID DEFAULT gen_random_uuid() PRIMARY KEY,
    invoice_id UUID REFERENCES invoices(id) ON DELETE CASCADE,
    stripe_payment_intent_id TEXT,
    paypal_payment_id TEXT,
    link_url TEXT NOT NULL,
    qr_code_url TEXT,
    expires_at TIMESTAMP WITH TIME ZONE,
    status TEXT DEFAULT 'active' CHECK (status IN ('active', 'expired', 'used', 'cancelled')),
    created_at TIMESTAMP WITH TIME ZONE DEFAULT NOW()
);

-- 9. Create audit_log table for tracking changes
CREATE TABLE IF NOT EXISTS audit_log (
    id UUID DEFAULT gen_random_uuid() PRIMARY KEY,
    user_id UUID REFERENCES auth.users(id) ON DELETE CASCADE,
    table_name TEXT NOT NULL,
    record_id UUID NOT NULL,
    action TEXT NOT NULL CHECK (action IN ('INSERT', 'UPDATE', 'DELETE')),
    old_values JSONB,
    new_values JSONB,
    created_at TIMESTAMP WITH TIME ZONE DEFAULT NOW()
);

-- 10. Create exchange_rates table for currency conversion
CREATE TABLE IF NOT EXISTS exchange_rates (
    id UUID DEFAULT gen_random_uuid() PRIMARY KEY,
    base_currency TEXT NOT NULL,
    target_currency TEXT NOT NULL,
    rate DECIMAL(10,6) NOT NULL,
    date DATE NOT NULL,
    source TEXT DEFAULT 'api',
    created_at TIMESTAMP WITH TIME ZONE DEFAULT NOW(),
    UNIQUE(base_currency, target_currency, date)
);

-- Create indexes for better performance
CREATE INDEX IF NOT EXISTS idx_time_entries_user_id ON time_entries(user_id);
CREATE INDEX IF NOT EXISTS idx_time_entries_client_id ON time_entries(client_id);
CREATE INDEX IF NOT EXISTS idx_time_entries_date ON time_entries(date);
CREATE INDEX IF NOT EXISTS idx_time_entries_billable ON time_entries(billable);

CREATE INDEX IF NOT EXISTS idx_expenses_user_id ON expenses(user_id);
CREATE INDEX IF NOT EXISTS idx_expenses_client_id ON expenses(client_id);
CREATE INDEX IF NOT EXISTS idx_expenses_date ON expenses(date);
CREATE INDEX IF NOT EXISTS idx_expenses_billable ON expenses(billable);

CREATE INDEX IF NOT EXISTS idx_email_notifications_invoice_id ON email_notifications(invoice_id);
CREATE INDEX IF NOT EXISTS idx_email_notifications_sent_at ON email_notifications(sent_at);

CREATE INDEX IF NOT EXISTS idx_recurring_schedules_next_date ON recurring_schedules(next_date);
CREATE INDEX IF NOT EXISTS idx_recurring_schedules_is_active ON recurring_schedules(is_active);

CREATE INDEX IF NOT EXISTS idx_payment_links_invoice_id ON payment_links(invoice_id);
CREATE INDEX IF NOT EXISTS idx_payment_links_status ON payment_links(status);

CREATE INDEX IF NOT EXISTS idx_audit_log_user_id ON audit_log(user_id);
CREATE INDEX IF NOT EXISTS idx_audit_log_table_record ON audit_log(table_name, record_id);
CREATE INDEX IF NOT EXISTS idx_audit_log_created_at ON audit_log(created_at);

CREATE INDEX IF NOT EXISTS idx_exchange_rates_currencies_date ON exchange_rates(base_currency, target_currency, date);

-- Enable Row Level Security for new tables
ALTER TABLE time_entries ENABLE ROW LEVEL SECURITY;
ALTER TABLE expenses ENABLE ROW LEVEL SECURITY;
ALTER TABLE email_notifications ENABLE ROW LEVEL SECURITY;
ALTER TABLE recurring_schedules ENABLE ROW LEVEL SECURITY;
ALTER TABLE payment_links ENABLE ROW LEVEL SECURITY;
ALTER TABLE audit_log ENABLE ROW LEVEL SECURITY;
ALTER TABLE exchange_rates ENABLE ROW LEVEL SECURITY;

-- Create RLS policies for time_entries
CREATE POLICY "Users can manage own time entries" ON time_entries
    FOR ALL USING (auth.uid() = user_id);

-- Create RLS policies for expenses
CREATE POLICY "Users can manage own expenses" ON expenses
    FOR ALL USING (auth.uid() = user_id);

-- Create RLS policies for email_notifications
CREATE POLICY "Users can view own email notifications" ON email_notifications
    FOR SELECT USING (auth.uid() = user_id);
CREATE POLICY "Users can insert own email notifications" ON email_notifications
    FOR INSERT WITH CHECK (auth.uid() = user_id);

-- Create RLS policies for recurring_schedules
CREATE POLICY "Users can manage own recurring schedules" ON recurring_schedules
    FOR ALL USING (auth.uid() = user_id);

-- Create RLS policies for payment_links
CREATE POLICY "Users can view payment links for own invoices" ON payment_links
    FOR SELECT USING (
        EXISTS (
            SELECT 1 FROM invoices 
            WHERE invoices.id = payment_links.invoice_id 
            AND invoices.user_id = auth.uid()
        )
    );
CREATE POLICY "Users can insert payment links for own invoices" ON payment_links
    FOR INSERT WITH CHECK (
        EXISTS (
            SELECT 1 FROM invoices 
            WHERE invoices.id = payment_links.invoice_id 
            AND invoices.user_id = auth.uid()
        )
    );

-- Create RLS policies for audit_log
CREATE POLICY "Users can view own audit log" ON audit_log
    FOR SELECT USING (auth.uid() = user_id);

-- Create RLS policies for exchange_rates (public read access)
CREATE POLICY "Anyone can view exchange rates" ON exchange_rates
    FOR SELECT USING (true);

-- Create functions for automatic audit logging
CREATE OR REPLACE FUNCTION audit_trigger_function()
RETURNS TRIGGER AS $$
BEGIN
    IF TG_OP = 'DELETE' THEN
        INSERT INTO audit_log (user_id, table_name, record_id, action, old_values)
        VALUES (auth.uid(), TG_TABLE_NAME, OLD.id, TG_OP, row_to_json(OLD));
        RETURN OLD;
    ELSIF TG_OP = 'UPDATE' THEN
        INSERT INTO audit_log (user_id, table_name, record_id, action, old_values, new_values)
        VALUES (auth.uid(), TG_TABLE_NAME, NEW.id, TG_OP, row_to_json(OLD), row_to_json(NEW));
        RETURN NEW;
    ELSIF TG_OP = 'INSERT' THEN
        INSERT INTO audit_log (user_id, table_name, record_id, action, new_values)
        VALUES (auth.uid(), TG_TABLE_NAME, NEW.id, TG_OP, row_to_json(NEW));
        RETURN NEW;
    END IF;
    RETURN NULL;
END;
$$ LANGUAGE plpgsql SECURITY DEFINER;

-- Create audit triggers for important tables
CREATE TRIGGER audit_invoices_trigger
    AFTER INSERT OR UPDATE OR DELETE ON invoices
    FOR EACH ROW EXECUTE FUNCTION audit_trigger_function();

CREATE TRIGGER audit_clients_trigger
    AFTER INSERT OR UPDATE OR DELETE ON clients
    FOR EACH ROW EXECUTE FUNCTION audit_trigger_function();

CREATE TRIGGER audit_payments_trigger
    AFTER INSERT OR UPDATE OR DELETE ON payments
    FOR EACH ROW EXECUTE FUNCTION audit_trigger_function();

-- Create function to update invoice totals when items change
CREATE OR REPLACE FUNCTION calculate_invoice_totals()
RETURNS TRIGGER AS $$
DECLARE
    item JSONB;
    subtotal DECIMAL(10,2) := 0;
    tax_amount DECIMAL(10,2) := 0;
    total DECIMAL(10,2) := 0;
BEGIN
    -- Calculate totals from items JSONB array
    FOR item IN SELECT * FROM jsonb_array_elements(NEW.items)
    LOOP
        subtotal := subtotal + (item->>'quantity')::DECIMAL * (item->>'price')::DECIMAL;
        tax_amount := tax_amount + (item->>'quantity')::DECIMAL * (item->>'price')::DECIMAL * COALESCE((item->>'vat_rate')::DECIMAL, 23) / 100;
    END LOOP;
    
    total := subtotal + tax_amount;
    
    NEW.subtotal := subtotal;
    NEW.tax_amount := tax_amount;
    NEW.total := total;
    
    RETURN NEW;
END;
$$ LANGUAGE plpgsql;

-- Create trigger to automatically calculate invoice totals
CREATE TRIGGER calculate_invoice_totals_trigger
    BEFORE INSERT OR UPDATE ON invoices
    FOR EACH ROW EXECUTE FUNCTION calculate_invoice_totals();

-- Create function to generate invoice numbers
CREATE OR REPLACE FUNCTION generate_invoice_number()
RETURNS TRIGGER AS $$
DECLARE
    year_suffix TEXT;
    next_number INTEGER;
    new_invoice_number TEXT;
BEGIN
    -- If invoice number is already set, don't change it
    IF NEW.number IS NOT NULL AND NEW.number != '' THEN
        RETURN NEW;
    END IF;
    
    -- Get current year suffix
    year_suffix := EXTRACT(YEAR FROM CURRENT_DATE)::TEXT;
    
    -- Get next number for this user and year
    SELECT COALESCE(MAX(
        CASE 
            WHEN number ~ ('^INV-' || year_suffix || '-\d+$') 
            THEN SUBSTRING(number FROM '^INV-' || year_suffix || '-(\d+)$')::INTEGER
            ELSE 0
        END
    ), 0) + 1
    INTO next_number
    FROM invoices 
    WHERE user_id = NEW.user_id;
    
    -- Generate new invoice number
    new_invoice_number := 'INV-' || year_suffix || '-' || LPAD(next_number::TEXT, 4, '0');
    
    NEW.number := new_invoice_number;
    
    RETURN NEW;
END;
$$ LANGUAGE plpgsql;

-- Create trigger to automatically generate invoice numbers
CREATE TRIGGER generate_invoice_number_trigger
    BEFORE INSERT ON invoices
    FOR EACH ROW EXECUTE FUNCTION generate_invoice_number();

-- Create function to handle recurring invoice creation
CREATE OR REPLACE FUNCTION create_recurring_invoice(schedule_id UUID)
RETURNS UUID AS $$
DECLARE
    schedule_record recurring_schedules%ROWTYPE;
    template_invoice invoices%ROWTYPE;
    new_invoice_id UUID;
    new_due_date DATE;
    next_schedule_date DATE;
BEGIN
    -- Get the schedule record
    SELECT * INTO schedule_record FROM recurring_schedules WHERE id = schedule_id;
    
    IF NOT FOUND OR NOT schedule_record.is_active THEN
        RETURN NULL;
    END IF;
    
    -- Get the template invoice
    SELECT * INTO template_invoice FROM invoices WHERE id = schedule_record.template_invoice_id;
    
    IF NOT FOUND THEN
        RETURN NULL;
    END IF;
    
    -- Calculate new due date (30 days from invoice date)
    new_due_date := schedule_record.next_date + INTERVAL '30 days';
    
    -- Create new invoice based on template
    INSERT INTO invoices (
        user_id, client_id, date, due_date, items, currency, language,
        status, is_recurring, recurring_interval
    ) VALUES (
        template_invoice.user_id,
        template_invoice.client_id,
        schedule_record.next_date,
        new_due_date,
        template_invoice.items,
        template_invoice.currency,
        template_invoice.language,
        'pending',
        TRUE,
        schedule_record.interval_type
    ) RETURNING id INTO new_invoice_id;
    
    -- Calculate next schedule date
    CASE schedule_record.interval_type
        WHEN 'weekly' THEN
            next_schedule_date := schedule_record.next_date + (schedule_record.interval_count * INTERVAL '1 week');
        WHEN 'monthly' THEN
            next_schedule_date := schedule_record.next_date + (schedule_record.interval_count * INTERVAL '1 month');
        WHEN 'quarterly' THEN
            next_schedule_date := schedule_record.next_date + (schedule_record.interval_count * INTERVAL '3 months');
        WHEN 'yearly' THEN
            next_schedule_date := schedule_record.next_date + (schedule_record.interval_count * INTERVAL '1 year');
    END CASE;
    
    -- Update schedule record
    UPDATE recurring_schedules 
    SET 
        next_date = next_schedule_date,
        created_count = created_count + 1,
        updated_at = NOW(),
        is_active = CASE 
            WHEN max_count IS NOT NULL AND created_count + 1 >= max_count THEN FALSE
            WHEN end_date IS NOT NULL AND next_schedule_date > end_date THEN FALSE
            ELSE TRUE
        END
    WHERE id = schedule_id;
    
    RETURN new_invoice_id;
END;
$$ LANGUAGE plpgsql SECURITY DEFINER;

-- Create function to update invoice status based on payments
CREATE OR REPLACE FUNCTION update_invoice_status_from_payments()
RETURNS TRIGGER AS $$
DECLARE
    invoice_total DECIMAL(10,2);
    paid_amount DECIMAL(10,2);
BEGIN
    -- Get invoice total
    SELECT total INTO invoice_total FROM invoices WHERE id = NEW.invoice_id;
    
    -- Calculate total paid amount for this invoice
    SELECT COALESCE(SUM(amount), 0) INTO paid_amount 
    FROM payments 
    WHERE invoice_id = NEW.invoice_id AND status = 'completed';
    
    -- Update invoice status based on payment
    IF paid_amount >= invoice_total THEN
        UPDATE invoices 
        SET status = 'paid', paid_date = CURRENT_DATE 
        WHERE id = NEW.invoice_id;
    END IF;
    
    RETURN NEW;
END;
$$ LANGUAGE plpgsql;

-- Create trigger to update invoice status when payment is completed
CREATE TRIGGER update_invoice_status_trigger
    AFTER INSERT OR UPDATE ON payments
    FOR EACH ROW 
    WHEN (NEW.status = 'completed')
    EXECUTE FUNCTION update_invoice_status_from_payments();

-- Insert default exchange rates (these should be updated regularly via API)
INSERT INTO exchange_rates (base_currency, target_currency, rate, date) VALUES
('PLN', 'EUR', 0.23, CURRENT_DATE),
('PLN', 'USD', 0.25, CURRENT_DATE),
('PLN', 'GBP', 0.20, CURRENT_DATE),
('EUR', 'PLN', 4.35, CURRENT_DATE),
('USD', 'PLN', 4.00, CURRENT_DATE),
('GBP', 'PLN', 5.00, CURRENT_DATE)
ON CONFLICT (base_currency, target_currency, date) DO NOTHING;

-- Create view for invoice statistics
CREATE OR REPLACE VIEW invoice_statistics AS
SELECT 
    i.user_id,
    COUNT(*) as total_invoices,
    COUNT(*) FILTER (WHERE i.status = 'paid') as paid_invoices,
    COUNT(*) FILTER (WHERE i.status = 'pending') as pending_invoices,
    COUNT(*) FILTER (WHERE i.status = 'overdue') as overdue_invoices,
    SUM(i.total) FILTER (WHERE i.status = 'paid') as total_revenue,
    AVG(i.total) as average_invoice_amount,
    AVG(CASE 
        WHEN i.status = 'paid' AND i.paid_date IS NOT NULL 
        THEN i.paid_date - i.due_date 
        ELSE NULL 
    END) as average_payment_delay_days
FROM invoices i
GROUP BY i.user_id;

-- Grant necessary permissions
GRANT SELECT ON invoice_statistics TO authenticated;

-- Create function to clean up old audit logs (run monthly)
CREATE OR REPLACE FUNCTION cleanup_old_audit_logs()
RETURNS INTEGER AS $$
DECLARE
    deleted_count INTEGER;
BEGIN
    DELETE FROM audit_log 
    WHERE created_at < NOW() - INTERVAL '1 year';
    
    GET DIAGNOSTICS deleted_count = ROW_COUNT;
    RETURN deleted_count;
END;
$$ LANGUAGE plpgsql SECURITY DEFINER;

-- Migration completed successfully
SELECT 'Database migration completed successfully' as status;

