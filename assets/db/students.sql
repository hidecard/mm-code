-- Mm Code V1 sample database: ကျူရှင်/ကျောင်းသား (tuition class)
-- SQLite dialect. Scores are out of 100. Fees are integer Myanmar kyat (MMK).

CREATE TABLE students (
    id INTEGER PRIMARY KEY,
    name_my TEXT NOT NULL,
    grade INTEGER NOT NULL,
    township TEXT NOT NULL
);

CREATE TABLE subjects (
    id INTEGER PRIMARY KEY,
    name_my TEXT NOT NULL
);

CREATE TABLE marks (
    student_id INTEGER NOT NULL REFERENCES students(id),
    subject_id INTEGER NOT NULL REFERENCES subjects(id),
    score INTEGER NOT NULL,
    PRIMARY KEY (student_id, subject_id)
);

-- လစဉ်ကြေး: monthly tuition fees. paid = 1 means the fee was paid.
-- Grade 12 pays 30000, grade 11 pays 25000, grade 10 pays 20000 per month.
CREATE TABLE fees (
    id INTEGER PRIMARY KEY,
    student_id INTEGER NOT NULL REFERENCES students(id),
    month TEXT NOT NULL,
    amount_mmk INTEGER NOT NULL,
    paid INTEGER NOT NULL
);

INSERT INTO students (id, name_my, grade, township) VALUES
(1,  'မောင်အောင်ခန့်',  12, 'လှိုင်'),
(2,  'မသင်းသင်း',       12, 'မရမ်းကုန်း'),
(3,  'မောင်ဇင်မိုး',     11, 'လှိုင်'),
(4,  'မဖြိုးဖြိုး',      11, 'အင်းစိန်'),
(5,  'မောင်ကောင်းထက်', 10, 'ကမာရွတ်'),
(6,  'မအေးအေးမော်',    12, 'လှိုင်'),
(7,  'မောင်ထွန်းထွန်း', 10, 'မရမ်းကုန်း'),
(8,  'မစုစုလှိုင်',     11, 'ကမာရွတ်'),
(9,  'မောင်ရဲရင့်',     12, 'အင်းစိန်'),
(10, 'မနှင်းဝတ်ရည်',   10, 'လှိုင်'),
(11, 'မောင်သက်ပိုင်',   11, 'မရမ်းကုန်း'),
(12, 'မမေမြတ်နိုး',     12, 'ကမာရွတ်');

INSERT INTO subjects (id, name_my) VALUES
(1, 'မြန်မာစာ'),
(2, 'အင်္ဂလိပ်စာ'),
(3, 'သင်္ချာ'),
(4, 'သိပ္ပံ'),
(5, 'လူမှုရေး');

-- Two marks are deliberately missing: student 4 has no လူမှုရေး mark yet,
-- and student 11 has no သိပ္ပံ mark yet (58 of 60 combinations present).
INSERT INTO marks (student_id, subject_id, score) VALUES
(1, 1, 78), (1, 2, 85), (1, 3, 92), (1, 4, 88), (1, 5, 74),
(2, 1, 88), (2, 2, 79), (2, 3, 76), (2, 4, 82), (2, 5, 90),
(3, 1, 66), (3, 2, 58), (3, 3, 70), (3, 4, 62), (3, 5, 68),
(4, 1, 72), (4, 2, 68), (4, 3, 55), (4, 4, 60),
(5, 1, 54), (5, 2, 47), (5, 3, 62), (5, 4, 57), (5, 5, 51),
(6, 1, 92), (6, 2, 95), (6, 3, 98), (6, 4, 94), (6, 5, 91),
(7, 1, 38), (7, 2, 42), (7, 3, 35), (7, 4, 45), (7, 5, 50),
(8, 1, 80), (8, 2, 84), (8, 3, 78), (8, 4, 85), (8, 5, 77),
(9, 1, 69), (9, 2, 73), (9, 3, 81), (9, 4, 75), (9, 5, 66),
(10, 1, 58), (10, 2, 64), (10, 3, 49), (10, 4, 53), (10, 5, 60),
(11, 1, 75), (11, 2, 70), (11, 3, 68), (11, 5, 72),
(12, 1, 85), (12, 2, 88), (12, 3, 90), (12, 4, 86), (12, 5, 84);

INSERT INTO fees (id, student_id, month, amount_mmk, paid) VALUES
(1,  1,  '2026-10', 30000, 1),
(2,  2,  '2026-10', 30000, 1),
(3,  3,  '2026-10', 25000, 1),
(4,  4,  '2026-10', 25000, 0),
(5,  5,  '2026-10', 20000, 1),
(6,  6,  '2026-10', 30000, 1),
(7,  7,  '2026-10', 20000, 0),
(8,  8,  '2026-10', 25000, 1),
(9,  9,  '2026-10', 30000, 0),
(10, 10, '2026-10', 20000, 1),
(11, 11, '2026-10', 25000, 1),
(12, 12, '2026-10', 30000, 1),
(13, 1,  '2026-11', 30000, 1),
(14, 4,  '2026-11', 25000, 0),
(15, 7,  '2026-11', 20000, 1),
(16, 9,  '2026-11', 30000, 1);
