import { readFileSync, writeFileSync } from 'node:fs';
import { JSDOM } from 'jsdom';

const fixtureDir = new URL('../fixtures/x/', import.meta.url);
export const fixtureHtml = (name) => readFileSync(new URL(name, fixtureDir), 'utf8');

/**
 * A page backed by a real DOM (jsdom) so the same serialised functions that run in Chrome run here.
 * `routes` maps a URL to { html } or { redirect: url }; `scrolls` lists the html shown after each wheel.
 */
export class FakePage {
  constructor(routes, { scrolls = [] } = {}) {
    this.routes = routes;
    this.scrolls = [...scrolls];
    this.visited = [];
    this.wheels = 0;
    this.shots = [];
    this.mouse = { wheel: async () => { this.wheels += 1; if (this.scrolls.length) this.load(this.currentUrl, this.scrolls.shift()); } };
  }

  load(url, html) {
    this.currentUrl = url;
    this.dom = new JSDOM(html, { url, runScripts: 'outside-only' });
  }

  async goto(url) {
    this.visited.push(url);
    let route = this.routes[url];
    let at = url;
    if (route?.redirect) { at = route.redirect; route = this.routes[at]; }
    this.load(at, route?.html ?? '<html><body>not found</body></html>');
  }

  async evaluate(expression) {
    // Chrome hands results back as plain JSON; do the same so jsdom's own Array/Object do not leak out.
    return JSON.parse(JSON.stringify(this.dom.window.eval(expression)));
  }

  async screenshot({ path }) {
    this.shots.push(path);
    writeFileSync(path, 'png');
  }
}

export const fakeBrowser = (page) => ({ page, closed: false, close() { this.closed = true; return Promise.resolve(); } });
