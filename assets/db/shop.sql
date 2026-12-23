-- Mm Code V1 sample database: ရပ်ကွက်စတိုးဆိုင် (neighbourhood shop)
-- SQLite dialect. Prices are integer Myanmar kyat (MMK). Dates are ISO text.

CREATE TABLE products (
    id INTEGER PRIMARY KEY,
    name_my TEXT NOT NULL,
    category TEXT NOT NULL,
    price_mmk INTEGER NOT NULL,
    stock INTEGER NOT NULL,
    expiry TEXT NOT NULL
);

CREATE TABLE customers (
    id INTEGER PRIMARY KEY,
    name_my TEXT NOT NULL,
    phone TEXT NOT NULL,
    township TEXT NOT NULL
);

CREATE TABLE sales (
    id INTEGER PRIMARY KEY,
    customer_id INTEGER NOT NULL REFERENCES customers(id),
    product_id INTEGER NOT NULL REFERENCES products(id),
    qty INTEGER NOT NULL,
    total_mmk INTEGER NOT NULL,
    sale_date TEXT NOT NULL
);

-- အကြွေးစာရင်း: money customers still owe the shop. paid = 1 means settled.
CREATE TABLE credit (
    id INTEGER PRIMARY KEY,
    customer_id INTEGER NOT NULL REFERENCES customers(id),
    amount_mmk INTEGER NOT NULL,
    due_date TEXT NOT NULL,
    paid INTEGER NOT NULL
);

INSERT INTO products (id, name_my, category, price_mmk, stock, expiry) VALUES
(1,  'ဆန် (၁ ပြည်)',          'အစားအသောက်',          3500, 120, '2027-06-30'),
(2,  'ဆီ (၁ လီတာ)',           'အစားအသောက်',          8500,  45, '2027-03-31'),
(3,  'သကြား (၁ ပိဿာ)',       'အစားအသောက်',          3200,  60, '2027-12-31'),
(4,  'ကြက်ဥ (၁၀ လုံး)',        'အစားအသောက်',          2800,  25, '2026-12-25'),
(5,  'နို့ဆီ (၁ ဘူး)',          'အဖျော်ယမကာ',          2200,  80, '2027-02-28'),
(6,  'လက်ဖက်ခြောက် (၁ ထုပ်)',  'အဖျော်ယမကာ',          1500,   8, '2027-08-31'),
(7,  'ကော်ဖီမစ် (၁ ထုပ်)',     'အဖျော်ယမကာ',           500, 200, '2027-01-15'),
(8,  'အချိုရည် (၁ ဘူး)',       'အဖျော်ယမကာ',          1200,   0, '2026-11-30'),
(9,  'ဆပ်ပြာ (၁ တုံး)',        'ကိုယ်ရေးသန့်ရှင်းရေး', 1000,  55, '2028-01-31'),
(10, 'သွားတိုက်ဆေး (၁ ဘူး)',   'ကိုယ်ရေးသန့်ရှင်းရေး', 3500,  12, '2027-05-31'),
(11, 'ခေါင်းလျှော်ရည် (၁ ဘူး)','ကိုယ်ရေးသန့်ရှင်းရေး', 6500,  18, '2027-09-30'),
(12, 'တစ်ရှူး (၁ ထုပ်)',       'အိမ်သုံးပစ္စည်း',        800,  90, '2028-06-30'),
(13, 'မီးခြစ် (၁ လုံး)',        'အိမ်သုံးပစ္စည်း',        300,   5, '2028-12-31'),
(14, 'ဖယောင်းတိုင် (၁ ထုပ်)',  'အိမ်သုံးပစ္စည်း',       1800,  40, '2028-03-31'),
(15, 'ငါးသေတ္တာ (၁ ဘူး)',      'အစားအသောက်',          4200,  35, '2027-04-30');

INSERT INTO customers (id, name_my, phone, township) VALUES
(1, 'ဒေါ်မေမေ',      '09-123-456-701', 'လှိုင်'),
(2, 'ဦးအောင်ကျော်',  '09-123-456-702', 'မရမ်းကုန်း'),
(3, 'မသီတာ',        '09-123-456-703', 'လှိုင်'),
(4, 'ကိုဇော်လင်း',    '09-123-456-704', 'အင်းစိန်'),
(5, 'ဒေါ်ခင်စန်း',    '09-123-456-705', 'မန္တလေး'),
(6, 'မောင်ထက်မြတ်',  '09-123-456-706', 'ကမာရွတ်'),
(7, 'မအိအိဖြိုး',    '09-123-456-707', 'မရမ်းကုန်း'),
(8, 'ဦးစိုးဝင်း',    '09-123-456-708', 'သင်္ဃန်းကျွန်း');

-- total_mmk always equals qty * the product price above.
INSERT INTO sales (id, customer_id, product_id, qty, total_mmk, sale_date) VALUES
(1,  1, 1,  2,  7000, '2026-10-02'),
(2,  2, 2,  1,  8500, '2026-10-03'),
(3,  1, 7, 10,  5000, '2026-10-05'),
(4,  3, 4,  2,  5600, '2026-10-07'),
(5,  4, 13, 5,  1500, '2026-10-10'),
(6,  5, 1,  5, 17500, '2026-10-12'),
(7,  2, 9,  3,  3000, '2026-10-15'),
(8,  6, 8,  6,  7200, '2026-10-18'),
(9,  7, 5,  4,  8800, '2026-10-20'),
(10, 3, 15, 2,  8400, '2026-10-22'),
(11, 1, 2,  2, 17000, '2026-11-01'),
(12, 4, 12, 10, 8000, '2026-11-03'),
(13, 6, 7,  20,10000, '2026-11-05'),
(14, 5, 3,  3,  9600, '2026-11-08'),
(15, 7, 11, 1,  6500, '2026-11-10'),
(16, 2, 1,  3, 10500, '2026-11-12'),
(17, 3, 6,  2,  3000, '2026-11-15'),
(18, 6, 10, 2,  7000, '2026-11-18'),
(19, 1, 4,  3,  8400, '2026-12-01'),
(20, 5, 15, 4, 16800, '2026-12-03');

INSERT INTO credit (id, customer_id, amount_mmk, due_date, paid) VALUES
(1, 1, 15000, '2026-12-10', 0),
(2, 2,  8000, '2026-11-20', 0),
(3, 3, 12000, '2026-11-25', 1),
(4, 4,  5000, '2026-12-15', 0),
(5, 6, 20000, '2026-11-30', 0),
(6, 7,  7500, '2026-12-05', 1),
(7, 1,  6000, '2026-11-15', 1),
(8, 5, 25000, '2026-12-20', 0);
