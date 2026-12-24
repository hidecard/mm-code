/// Pure-logic tests for the React/Vue framework preview: JSX
/// transform, Vue SFC-lite transform, and the document builders.
/// No WebView, no asset loading — library sources are passed in as
/// marker strings.
library;

import 'package:flutter_test/flutter_test.dart';
import 'package:mm_code/domain/jsx_transform.dart';
import 'package:mm_code/runtime/framework_preview.dart';

void main() {
  group('transformJsx', () {
    test('element with string attribute and text child', () {
      expect(
        transformJsx('const el = <div className="box">Hello</div>;'),
        'const el = React.createElement("div", {className: "box"}, '
        '"Hello");',
      );
    });

    test('self-closing, boolean, expression and data attributes', () {
      expect(
        transformJsx('<input type="text" disabled value={name} data-id="7" />'),
        'React.createElement("input", {type: "text", disabled: true, '
        'value: (name), "data-id": "7"})',
      );
    });

    test('expression children keep surrounding text', () {
      expect(
        transformJsx('return <p>Count: {count + 1} items</p>;'),
        'return React.createElement("p", null, "Count: ", '
        '(count + 1), " items");',
      );
    });

    test('nested JSX inside a map callback', () {
      expect(
        transformJsx(
          'return <ul>{items.map((it) => '
          '<li key={it.id}>{it.name}</li>)}</ul>;',
        ),
        'return React.createElement("ul", null, '
        '(items.map((it) => React.createElement("li", '
        '{key: (it.id)}, (it.name)))));',
      );
    });

    test('fragment', () {
      expect(
        transformJsx('const x = <><h1>A</h1><p>B</p></>;'),
        'const x = React.createElement(React.Fragment, null, '
        'React.createElement("h1", null, "A"), '
        'React.createElement("p", null, "B"));',
      );
    });

    test('capitalized and member components are not quoted', () {
      expect(
        transformJsx('const x = <App title="Hi" />;'),
        'const x = React.createElement(App, {title: "Hi"});',
      );
      expect(
        transformJsx('const x = <Foo.Bar baz={1} />;'),
        'const x = React.createElement(Foo.Bar, {baz: (1)});',
      );
    });

    test('spread attributes preserve order via Object.assign', () {
      expect(
        transformJsx('const x = <div {...props} id="a" {...more} />;'),
        'const x = React.createElement("div", '
        'Object.assign({}, (props), {id: "a"}, (more)));',
      );
    });

    test('comment containers are dropped', () {
      expect(
        transformJsx('return <div>{/* note */}<p>x</p></div>;'),
        'return React.createElement("div", null, '
        'React.createElement("p", null, "x"));',
      );
    });

    test('multiline text whitespace collapses', () {
      expect(
        transformJsx(
          'return (\n  <div>\n    Hello\n    <b>world</b>\n'
          '    again\n  </div>\n);',
        ),
        'return (\n  React.createElement("div", null, "Hello", '
        'React.createElement("b", null, "world"), "again")\n);',
      );
    });

    test('ternary and && expression positions', () {
      expect(
        transformJsx('const x = ok ? <p>yes</p> : <p>no</p>;'),
        'const x = ok ? React.createElement("p", null, "yes") : '
        'React.createElement("p", null, "no");',
      );
      expect(
        transformJsx('return <div>{show && <span>hi</span>}</div>;'),
        'return React.createElement("div", null, '
        '(show && React.createElement("span", null, "hi")));',
      );
    });

    test('comparisons are untouched', () {
      const code =
          'if (a < b && x<y && c <= d) { f(a<b); } '
          'const ok = list.length < 3;';
      expect(transformJsx(code), code);
      expect(containsJsx(code), isFalse);
    });

    test('generics-like code is untouched', () {
      const code = 'const v = foo<string>(x);';
      expect(transformJsx(code), code);
    });

    test('< inside strings, comments, templates, regex is untouched', () {
      const code =
          'const s = "<div>not jsx</div>";\n'
          "// <p>nope</p>\n"
          '/* <span>x</span> */\n'
          'const t = `<b>\${name}</b>`;\n'
          'const r = /<div>/g;';
      expect(transformJsx(code), code);
      expect(containsJsx(code), isFalse);
    });

    test('containsJsx detects real JSX', () {
      expect(containsJsx('return <div />;'), isTrue);
      expect(containsJsx('const x = 1;'), isFalse);
    });

    test('malformed JSX throws FormatException with line info', () {
      expect(
        () => transformJsx('const x = <div></span>;'),
        throwsA(
          isA<FormatException>().having(
            (e) => e.message,
            'message',
            contains('line 1'),
          ),
        ),
      );
      expect(
        () => transformJsx('const a = 1;\nconst x = <div>hi'),
        throwsA(
          isA<FormatException>().having(
            (e) => e.message,
            'message',
            contains('line 2'),
          ),
        ),
      );
      expect(
        () => transformJsx('const x = <div title="oops></div>;'),
        throwsFormatException,
      );
    });
  });

  group('transformVueSfc', () {
    test('template + script export default + style', () {
      final result = transformVueSfc(
        '<template><p>{{ msg }}</p></template>\n'
        '<script>\n'
        "export default { data() { return { msg: 'hi' }; } };\n"
        '</script>\n'
        '<style>p { color: red; }</style>',
      );
      expect(result.js, contains('const __mmApp = {'));
      expect(result.js, contains('__mmApp.template = "<p>{{ msg }}</p>";'));
      expect(result.js, contains("Vue.createApp(__mmApp).mount('#root');"));
      expect(result.js, isNot(contains('export default')));
      expect(result.css, 'p { color: red; }');
    });

    test('nested template tags are depth-counted', () {
      final result = transformVueSfc(
        '<template><div><template v-if="ok"><b>yes</b></template>'
        '</div></template>'
        '<script>export default { data: () => ({ ok: true }) };</script>',
      );
      expect(
        result.js,
        contains(
          '__mmApp.template = "<div><template v-if=\\"ok\\">'
          '<b>yes</b></template></div>";',
        ),
      );
    });

    test('plain createApp JavaScript passes through unchanged', () {
      const code = "Vue.createApp(App).mount('#root');";
      final result = transformVueSfc(code);
      expect(result.js, code);
      expect(result.css, isEmpty);
    });

    test('template-only SFC mounts a template app', () {
      final result = transformVueSfc('<template><h1>Hi</h1></template>');
      expect(
        result.js,
        'Vue.createApp({ template: "<h1>Hi</h1>" }).mount(\'#root\');',
      );
      expect(result.css, isEmpty);
    });
  });

  group('buildReactDocument', () {
    const reactJs = '/*REACT_LIB*/';
    const reactDomJs = '/*REACT_DOM_LIB*/';

    test('contains root, offline CSP, libraries and dialog bridge', () {
      final doc = buildReactDocument(
        code: 'function App() { return <h1>Hi</h1>; }',
        reactJs: reactJs,
        reactDomJs: reactDomJs,
      );
      expect(doc, contains('<div id="root"></div>'));
      expect(doc, contains("default-src 'none'"));
      expect(doc, contains("script-src 'unsafe-inline'"));
      expect(doc, contains("style-src 'unsafe-inline'"));
      expect(doc, contains('img-src data:'));
      expect(doc, contains(reactJs));
      expect(doc, contains(reactDomJs));
      expect(doc, contains('window.prompt ='));
      expect(doc, contains('MmCode'));
      // JSX was transformed, hooks pre-destructured.
      expect(doc, contains('React.createElement("h1", null, "Hi")'));
      expect(doc, contains('useState'));
      expect(doc, isNot(contains('<h1>Hi</h1>')));
    });

    test('auto-renders App when createRoot is absent', () {
      final doc = buildReactDocument(
        code: 'const App = () => <p>x</p>;',
        reactJs: reactJs,
        reactDomJs: reactDomJs,
      );
      expect(
        doc,
        contains(
          "ReactDOM.createRoot(document.getElementById('root'))"
          '.render(React.createElement(App));',
        ),
      );
    });

    test('no auto-render when learner calls createRoot', () {
      final doc = buildReactDocument(
        code:
            'function App() { return <p>x</p>; }\n'
            "ReactDOM.createRoot(document.getElementById('root'))"
            '.render(<App />);',
        reactJs: reactJs,
        reactDomJs: reactDomJs,
      );
      expect('.render(React.createElement(App))'.allMatches(doc).length, 0);
      expect(doc, contains('.render(React.createElement(App, null))'));
    });

    test('no auto-render without an App definition', () {
      final doc = buildReactDocument(
        code: 'console.log(<p>x</p>);',
        reactJs: reactJs,
        reactDomJs: reactDomJs,
      );
      expect(doc, isNot(contains('createRoot')));
    });

    test('framework imports are stripped', () {
      final doc = buildReactDocument(
        code:
            "import React, { useState } from 'react';\n"
            'function App() { return <p>x</p>; }',
        reactJs: reactJs,
        reactDomJs: reactDomJs,
      );
      expect(doc, isNot(contains("from 'react'")));
    });

    test('malformed JSX is reported in the document, not thrown', () {
      final doc = buildReactDocument(
        code: 'function App() { return <div></span>; }',
        reactJs: reactJs,
        reactDomJs: reactDomJs,
      );
      expect(doc, contains('throw new Error('));
      expect(doc, contains('Mismatched closing tag'));
    });

    test('closing script tags in code and libraries are escaped', () {
      final doc = buildReactDocument(
        code: 'const s = "</script>";',
        reactJs: 'var x = "</script>";',
        reactDomJs: reactDomJs,
      );
      expect(doc, contains(r'<\/script>'));
      // Real closers only: console capture, dialog bridge, react,
      // react-dom, learner script.
      expect('</script>'.allMatches(doc).length, 5);
    });
  });

  group('buildVueDocument', () {
    const vueJs = '/*VUE_LIB*/';

    test('SFC: root, CSP, library, template, merged style', () {
      final doc = buildVueDocument(
        code:
            '<template><p>{{ msg }}</p></template>'
            "<script>export default { data: () => ({ msg: 'hi' }) };"
            '</script>'
            '<style>p { color: red; }</style>',
        vueJs: vueJs,
        css: 'body { margin: 0; }',
      );
      expect(doc, contains('<div id="root"></div>'));
      expect(doc, contains("default-src 'none'"));
      expect(doc, contains(vueJs));
      expect(doc, contains('window.prompt ='));
      expect(doc, contains('__mmApp.template = "<p>{{ msg }}</p>";'));
      expect(doc, contains("Vue.createApp(__mmApp).mount('#root');"));
      expect(doc, contains('body { margin: 0; }'));
      expect(doc, contains('p { color: red; }'));
      expect(doc, contains('createApp, ref, reactive'));
    });

    test('auto-mounts an App options object that never mounts', () {
      final doc = buildVueDocument(
        code: "const App = { template: '<p>x</p>' };",
        vueJs: vueJs,
      );
      expect(doc, contains("Vue.createApp(App).mount('#root');"));
    });

    test('no auto-mount when learner mounts the app', () {
      final doc = buildVueDocument(
        code:
            "const App = { template: '<p>x</p>' };\n"
            "createApp(App).mount('#root');",
        vueJs: vueJs,
      );
      expect("Vue.createApp(App).mount('#root')".allMatches(doc).length, 0);
      expect(doc, contains("createApp(App).mount('#root');"));
    });

    test('plain composition-API code passes through', () {
      final doc = buildVueDocument(
        code:
            "import { createApp, ref } from 'vue';\n"
            "createApp({ setup() { return { n: ref(0) }; } })"
            ".mount('#root');",
        vueJs: vueJs,
      );
      expect(doc, isNot(contains("from 'vue'")));
      expect(doc, contains('setup()'));
    });
  });
}
