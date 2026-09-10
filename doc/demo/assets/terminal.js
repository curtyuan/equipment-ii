/* ii demo terminal engine — static, dependency-free.
 *
 * A .demo[data-scene] block contains one or more .term windows (single pane,
 * or a .panes.duo grid for two synchronized panes). The scene is an array of
 * steps registered on window.II_SCENES[sceneId]:
 *
 *   { d?: delayMs before this step, p?: pane index (default 0),
 *     k: 'cmd' | 'out' | 'note', s: text }
 *
 *   cmd  -> plain text typed character-by-character after a prompt
 *   out  -> HTML allowed (trusted author content), revealed line by line;
 *           an empty string renders as a blank line
 *   note -> dim italic annotation line
 *
 * Scenes auto-play when scrolled into view and can be replayed with the
 * button in each demo bar. prefers-reduced-motion renders instantly.
 */
(function () {
  'use strict';

  var TYPE_MS = 14;      // per character while typing a command
  var LINE_MS = 90;      // gap between revealed output lines

  var reduced = false;
  try {
    reduced = window.matchMedia && matchMedia('(prefers-reduced-motion: reduce)').matches;
  } catch (e) { /* keep motion */ }

  function sleep(ms) {
    return new Promise(function (resolve) { setTimeout(resolve, reduced ? 0 : ms); });
  }

  function line(cls) {
    var n = document.createElement('div');
    n.className = 'tline' + (cls ? ' ' + cls : '');
    return n;
  }

  // Move the pane cursor to the end of `target` (a line element).
  function park(cursor, target) {
    target.appendChild(cursor);
  }

  function scroll(body) {
    body.scrollTop = body.scrollHeight;
  }

  function play(demo) {
    var scene = window.II_SCENES[demo.getAttribute('data-scene')];
    if (!scene || !scene.length) return Promise.resolve();

    var gen = (demo._gen = (demo._gen || 0) + 1);
    var terms = Array.prototype.slice.call(demo.querySelectorAll('.term'));
    var bodies = terms.map(function (t) { return t.querySelector('.term-body'); });
    var cursors = bodies.map(function () {
      var c = document.createElement('span');
      c.className = 'cursor';
      return c;
    });
    bodies.forEach(function (b) { b.textContent = ''; });

    function alive() { return demo._gen === gen; }

    function step(i) {
      if (!alive()) return Promise.resolve();
      if (i >= scene.length) return Promise.resolve();
      var st = scene[i];
      var p = typeof st.p === 'number' ? st.p : 0;
      var body = bodies[p] || bodies[0];
      var cursor = cursors[p] || cursors[0];

      // The next step's own delay (if any) is applied here, after this step's
      // processing has finished.
      function next() {
        var nd = scene[i + 1] && scene[i + 1].d;
        return sleep(nd || 0).then(function () { return step(i + 1); });
      }

      if (st.k === 'cmd') {
        var cl = line('tcmd');
        var prompt = document.createElement('span');
        prompt.className = 'tprompt';
        prompt.textContent = '\u276f ';
        var txt = document.createElement('span');
        txt.className = 'ttext';
        cl.appendChild(prompt);
        cl.appendChild(txt);
        body.appendChild(cl);
        park(cursor, cl);
        scroll(body);

        var chars = st.s.split('');
        function type(j) {
          if (!alive()) return Promise.resolve();
          if (j >= chars.length) return sleep(reduced ? 0 : 120).then(next);
          txt.textContent += chars[j];
          scroll(body);
          return sleep(TYPE_MS).then(function () { return type(j + 1); });
        }
        return type(0);
      }

      if (st.k === 'out') {
        var lines = st.s.split('\n');
        function reveal(k) {
          if (!alive()) return Promise.resolve();
          if (k >= lines.length) return next();
          var ol = line(lines[k] ? 'tout' : 'tblank');
          if (lines[k]) ol.innerHTML = lines[k]; // trusted author content
          body.appendChild(ol);
          park(cursor, ol);
          scroll(body);
          return sleep(LINE_MS).then(function () { return reveal(k + 1); });
        }
        return reveal(0);
      }

      if (st.k === 'note') {
        var nl = line('tnote');
        nl.textContent = st.s;
        body.appendChild(nl);
        park(cursor, nl);
        scroll(body);
        return sleep(reduced ? 0 : 260).then(next);
      }

      return next();
    }

    // Initial settle delay; also carries scene[0].d if the author set one.
    var d0 = (scene[0] && scene[0].d) || 150;
    return sleep(d0).then(function () { return step(0); });
  }

  function init() {
    var demos = Array.prototype.slice.call(document.querySelectorAll('.demo[data-scene]'));
    demos.forEach(function (demo) {
      var btn = demo.querySelector('.replay');
      if (btn) btn.addEventListener('click', function () { play(demo); });
    });

    if (!('IntersectionObserver' in window)) {
      demos.forEach(play);
      return;
    }
    var io = new IntersectionObserver(function (entries) {
      entries.forEach(function (en) {
        if (en.isIntersecting && !en.target._played) {
          en.target._played = true;
          play(en.target);
          io.unobserve(en.target);
        }
      });
    }, { threshold: 0.35 });
    demos.forEach(function (d) { io.observe(d); });
  }

  if (document.readyState === 'loading') {
    document.addEventListener('DOMContentLoaded', init);
  } else {
    init();
  }
})();
