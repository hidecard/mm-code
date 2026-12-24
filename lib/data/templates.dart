import '../models/models.dart';
import 'framework_starters.dart';

class ProjectTemplate {
  final String nameMm;
  final String nameEn;
  final String descMm;
  final CodeLanguage language;
  final Map<String, String> files;

  const ProjectTemplate({
    required this.nameMm,
    required this.nameEn,
    required this.descMm,
    required this.language,
    required this.files,
  });

  String name(bool mm) => mm ? nameMm : nameEn;
}

const List<ProjectTemplate> kTemplates = [
  ProjectTemplate(
    nameMm: 'ဈေးတွက်စက်',
    nameEn: 'Shop calculator',
    descMm: 'ပစ္စည်းဈေးနဲ့ အရေအတွက် ထည့်ပြီး စုစုပေါင်း တွက်ပေးတယ်',
    language: CodeLanguage.python,
    files: {
      'main.py': r'''# ဆိုင်အတွက် ဈေးတွက်စက်
# ပစ္စည်းတစ်ခုချင်းရဲ့ ဈေးနဲ့ အရေအတွက်ကို ထည့်ပါ

total = 0

while True:
    name = input("ပစ္စည်းအမည် (ပြီးရင် done ရိုက်ပါ): ")
    if name == "done":
        break
    price = int(input("တစ်ခုဈေး (ကျပ်): "))
    qty = int(input("အရေအတွက်: "))
    subtotal = price * qty
    total = total + subtotal
    print(name, ":", subtotal, "ကျပ်")

print("စုစုပေါင်း:", total, "ကျပ်")
''',
    },
  ),
  ProjectTemplate(
    nameMm: 'မေးခွန်းဂိမ်း',
    nameEn: 'Quiz game',
    descMm: 'မေးခွန်း ၃ ခု ဖြေပြီး အမှတ် တွက်ပေးတဲ့ ဂိမ်း',
    language: CodeLanguage.python,
    files: {
      'main.py': r'''# မေးခွန်းဂိမ်း - အဖြေမှန်ရင် ၁ မှတ် ရမယ်

questions = [
    ("မြန်မာနိုင်ငံ မြို့တော်က ဘာလဲ? ", "နေပြည်တော်"),
    ("၇ x ၈ = ဘယ်လောက်လဲ? ", "56"),
    ("ရေရဲ့ ဓာတုသင်္ကေတက ဘာလဲ? ", "H2O"),
]

score = 0
for question, answer in questions:
    user_answer = input(question)
    if user_answer.strip() == answer:
        print("မှန်ပါတယ်")
        score = score + 1
    else:
        print("မှားပါတယ်။ အဖြေမှန်က", answer)

print("သင့်အမှတ်:", score, "/", len(questions))
''',
    },
  ),
  ProjectTemplate(
    nameMm: 'ဆိုင်ပစ္စည်းစာရင်း',
    nameEn: 'Shop stock list',
    descMm: 'လက်ကျန်နည်းတဲ့ ပစ္စည်းတွေကို သတိပေးတယ်',
    language: CodeLanguage.python,
    files: {
      'main.py': r'''# ဆိုင်ပစ္စည်း လက်ကျန်စာရင်း
# လက်ကျန် ၁၀ အောက် နည်းရင် သတိပေးမယ်

stock = {
    "ဆန်": 120,
    "ဆီ": 45,
    "လက်ဖက်ခြောက်": 8,
    "မီးခြစ်": 5,
    "ဆပ်ပြာ": 55,
}

for name, qty in stock.items():
    if qty < 10:
        print(name, "- လက်ကျန်", qty, "ပဲ ကျန်တယ်၊ ထပ်မှာပါ")
    else:
        print(name, "- လက်ကျန်", qty)

# ပစ္စည်းအသစ် ထည့်ချင်ရင် ဒီလို ထည့်ပါ
# stock["သကြား"] = 60
''',
    },
  ),
  ProjectTemplate(
    nameMm: 'လုပ်စရာစာရင်း',
    nameEn: 'To-do list',
    descMm: 'JavaScript နဲ့ လုပ်စရာတွေ မှတ်ပြီး ပြီးတာကို အမှတ်ခြစ်တယ်',
    language: CodeLanguage.javascript,
    files: {
      'main.js': r'''// လုပ်စရာစာရင်း (JavaScript)
// ပြီးသွားတာတွေကို done: true လို့ ပြောင်းကြည့်ပါ

const todos = [
  { text: "Python သင်ခန်းစာ ဖတ်ရန်", done: true },
  { text: "လေ့ကျင့်ခန်း ၅ ခု လုပ်ရန်", done: false },
  { text: "ဆိုင်အတွက် ပစ္စည်းမှာရန်", done: false },
];

let finished = 0;
for (const todo of todos) {
  if (todo.done) {
    console.log("[ပြီး] " + todo.text);
    finished = finished + 1;
  } else {
    console.log("[မပြီး] " + todo.text);
  }
}

console.log("ပြီးတာ " + finished + " / " + todos.length);
''',
    },
  ),
  ProjectTemplate(
    nameMm: 'ဆိုင် SQL မေးခွန်းများ',
    nameEn: 'Shop SQL queries',
    descMm: 'Sample ဆိုင် database မှာ စမ်းမေးကြည့်ဖို့ query များ',
    language: CodeLanguage.sql,
    files: {
      'query.sql': r'''-- ဆိုင် sample database အတွက် query များ
-- တစ်ခု ရွေးပြီး Run နှိပ်ပါ (သို့မဟုတ် အကုန် run ကြည့်ပါ)

-- ဈေး ၅၀၀၀ အထက် ပစ္စည်းများ
SELECT name_my, price_mmk
FROM products
WHERE price_mmk > 5000
ORDER BY price_mmk DESC;
''',
    },
  ),
  ProjectTemplate(
    nameMm: 'နှုတ်ခွန်းဆက် စာမျက်နှာ',
    nameEn: 'Greeting page',
    descMm: 'HTML + CSS + JavaScript သုံးဖိုင်တွဲ နမူနာ',
    language: CodeLanguage.html,
    files: {
      'index.html': r'''<!DOCTYPE html>
<html lang="my">
<head>
  <meta charset="utf-8">
  <meta name="viewport" content="width=device-width, initial-scale=1">
  <title>နှုတ်ခွန်းဆက်ပါတယ်</title>
</head>
<body>
  <div class="card">
    <h1 id="title">မင်္ဂလာပါ</h1>
    <p>ဒါက ကျွန်တော့်ရဲ့ ပထမဆုံး web စာမျက်နှာပါ။</p>
    <button id="btn">နှိပ်ကြည့်ပါ</button>
  </div>
</body>
</html>
''',
      'style.css': r'''body {
  font-family: sans-serif;
  background: #e0f2f1;
  display: flex;
  justify-content: center;
  padding: 24px;
}

.card {
  background: white;
  border-radius: 16px;
  padding: 24px;
  text-align: center;
  max-width: 320px;
}

h1 {
  color: #00796b;
}

button {
  background: #00796b;
  color: white;
  border: none;
  border-radius: 8px;
  padding: 10px 20px;
  font-size: 16px;
}
''',
      'script.js': r'''// ခလုတ်နှိပ်ရင် ခေါင်းစဉ် ပြောင်းမယ်
let count = 0;
document.getElementById("btn").addEventListener("click", function () {
  count = count + 1;
  document.getElementById("title").textContent =
    "နှိပ်တာ " + count + " ကြိမ် ရှိပါပြီ";
  console.log("ခလုတ် နှိပ်လိုက်ပါတယ်:", count);
});
''',
    },
  ),

  ProjectTemplate(
    nameMm: 'React Counter',
    nameEn: 'React counter',
    descMm: 'useState နဲ့ ခလုတ် နှိပ်တာ ရေတွက်တဲ့ React component',
    language: CodeLanguage.react,
    files: {'App.jsx': kReactStarter},
  ),
  ProjectTemplate(
    nameMm: 'Vue Counter',
    nameEn: 'Vue counter',
    descMm: 'createApp + template နဲ့ ခလုတ် နှိပ်တာ ရေတွက်တဲ့ Vue app',
    language: CodeLanguage.vue,
    files: {'App.vue': kVueStarter},
  ),
  ProjectTemplate(
    nameMm: 'Vite + React Project',
    nameEn: 'Vite + React project',
    descMm: 'Vite project structure အပြည့် — Preview က src/App.jsx ကို ပြတယ် (dev server ဖုန်းမှာ မရပါ)',
    language: CodeLanguage.vite,
    files: kViteTemplateFiles,
  ),
];
