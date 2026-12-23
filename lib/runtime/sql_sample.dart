/// Sample databases for the SQL track — metadata only.
///
/// The exact seed data comes from the content stream and ships as asset
/// files (`assets/db/shop.sql`, `assets/db/students.sql`); [SqlRunner]
/// loads the seed SQL text from [SampleDatabase.assetPath] via
/// rootBundle and executes its statements when seeding/resetting the
/// sandbox. Exercises were validated against these exact seeds, so do
/// not edit the .sql files or this schema description independently.
///
/// [SampleDatabase.setupStatements] is kept for API compatibility and is
/// empty: the asset file is the single source of truth for seed data.
library;

class SampleDatabase {
  final String id;
  final String labelMm;
  final String labelEn;

  /// Human-readable schema for the UI (real tables/columns from the
  /// seed asset).
  final String schemaDescription;

  /// Asset path of the seed SQL file, e.g. `assets/db/shop.sql`.
  final String assetPath;

  /// Always empty — seed statements live in [assetPath]. Kept so older
  /// call sites compile; [SqlRunner] ignores it when [assetPath] is set.
  final List<String> setupStatements;

  const SampleDatabase({
    required this.id,
    required this.labelMm,
    required this.labelEn,
    required this.schemaDescription,
    required this.assetPath,
    this.setupStatements = const [],
  });
}

const Map<String, SampleDatabase> kSampleDatabases = {
  'shop': SampleDatabase(
    id: 'shop',
    labelMm: 'ရပ်ကွက်စတိုးဆိုင်',
    labelEn: 'Neighbourhood Shop',
    assetPath: 'assets/db/shop.sql',
    schemaDescription:
        'products(id, name_my, category, price_mmk, stock, expiry)\n'
        'customers(id, name_my, phone, township)\n'
        'sales(id, customer_id, product_id, qty, total_mmk, sale_date)\n'
        'credit(id, customer_id, amount_mmk, due_date, paid)\n'
        'စျေးနှုန်းများ MMK (ကျပ်) ဖြင့်၊ paid = 1 ဆိုလျှင် ပေးပြီးဖြစ်ပါသည်။',
  ),
  'students': SampleDatabase(
    id: 'students',
    labelMm: 'ကျူရှင်/ကျောင်းသား',
    labelEn: 'Tuition Students',
    assetPath: 'assets/db/students.sql',
    schemaDescription:
        'students(id, name_my, grade, township)\n'
        'subjects(id, name_my)\n'
        'marks(student_id, subject_id, score)\n'
        'fees(id, student_id, month, amount_mmk, paid)\n'
        'score သည် 0–100၊ လစဉ်ကြေး MMK ဖြင့်၊ paid = 1 ဆိုလျှင် ပေးပြီးဖြစ်ပါသည်။',
  ),
};
