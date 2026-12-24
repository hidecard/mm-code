/// React / Vue / Vite starter + template code.
///
/// React/Vue preview runs fully offline with bundled framework
/// builds (assets/framework/, see framework_preview.dart). Vite is
/// honest: a real Vite dev server needs Node and cannot run on the
/// phone, so the Vite template shows the real project structure and
/// previews src/App.jsx through the same React pipeline.
library;

const String kReactStarter = r'''// မင်္ဂလာပါ။ ဒီမှာ React component ရေးပြီး Preview နှိပ်ပါ။
function App() {
  const [count, setCount] = useState(0);
  return (
    <div style={{ fontFamily: "sans-serif", padding: 24 }}>
      <h1>မင်္ဂလာပါ React</h1>
      <p>ခလုတ် နှိပ်တာ {count} ကြိမ် ရှိပါပြီ။</p>
      <button onClick={() => setCount(count + 1)}>နှိပ်ကြည့်ပါ</button>
    </div>
  );
}
''';

const String kVueStarter = r'''// မင်္ဂလာပါ။ ဒီမှာ Vue app ရေးပြီး Preview နှိပ်ပါ။
createApp({
  data() {
    return { count: 0 };
  },
  template: `
    <div style="font-family: sans-serif; padding: 24px">
      <h1>မင်္ဂလာပါ Vue</h1>
      <p>ခလုတ် နှိပ်တာ {{ count }} ကြိမ် ရှိပါပြီ။</p>
      <button @click="count++">နှိပ်ကြည့်ပါ</button>
    </div>
  `
}).mount('#root');
''';

/// Vite project structure. Preview = src/App.jsx via React pipeline
/// (no dev server on phone — labelled in the file comments + UI).
const Map<String, String> kViteTemplateFiles = {
  'package.json': r'''{
  "name": "mm-vite-app",
  "private": true,
  "version": "0.0.0",
  "type": "module",
  "scripts": {
    "dev": "vite",
    "build": "vite build",
    "preview": "vite preview"
  },
  "dependencies": {
    "react": "^18.3.1",
    "react-dom": "^18.3.1"
  },
  "devDependencies": {
    "@vitejs/plugin-react": "^4.3.1",
    "vite": "^5.4.0"
  }
}
''',
  'vite.config.js': r'''import { defineConfig } from 'vite';
import react from '@vitejs/plugin-react';

// Vite config — computer မှာ npm run dev လုပ်ရင် သုံးပါတယ်။
export default defineConfig({
  plugins: [react()],
});
''',
  'index.html': r'''<!doctype html>
<html lang="my">
  <head>
    <meta charset="UTF-8" />
    <meta name="viewport" content="width=device-width, initial-scale=1.0" />
    <title>Mm Vite App</title>
  </head>
  <body>
    <div id="root"></div>
    <script type="module" src="/src/main.jsx"></script>
  </body>
</html>
''',
  'src/main.jsx': r'''import React from 'react';
import ReactDOM from 'react-dom/client';
import App from './App.jsx';
import './index.css';

// Computer မှာ Vite dev server က ဒီ file ကနေ စပါတယ်။
ReactDOM.createRoot(document.getElementById('root')).render(
  <React.StrictMode>
    <App />
  </React.StrictMode>,
);
''',
  'src/App.jsx': r'''// Vite project ရဲ့ App component ပါ။
// Mm Code မှာ Preview နှိပ်ရင် ဒီ file ကို React pipeline နဲ့ ပြပေးပါတယ်
// (ဖုန်းမှာ Vite dev server မ run နိုင်ပါ — computer မှာ npm run dev သုံးပါ)။
function App() {
  const [count, setCount] = useState(0);
  return (
    <div style={{ fontFamily: "sans-serif", padding: 24 }}>
      <h1>Vite + React</h1>
      <p>Count: {count}</p>
      <button onClick={() => setCount(count + 1)}>Count တိုးမယ်</button>
    </div>
  );
}
''',
  'src/index.css': r'''body {
  font-family: sans-serif;
  margin: 0;
  padding: 24px;
}
''',
};
