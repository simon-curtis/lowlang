const crawler = /bot|crawl|spider|preview|facebookexternalhit/i;

function prefersMarkdown(request) {
  if (request.method !== "GET" && request.method !== "HEAD") {
    return false;
  }
  if ((request.headers.get("accept") ?? "").includes("text/html")) {
    return false;
  }
  return !crawler.test(request.headers.get("user-agent") ?? "");
}

function markdownPath(pathname) {
  if (pathname === "/packages" || pathname.endsWith("/")) {
    return `${pathname.replace(/\/$/, "")}/index.md`;
  }
  return `${pathname.replace(/\.html$/, "")}.md`;
}

function varied(response, headers = {}) {
  const answer = new Response(response.body, response);
  for (const [name, value] of Object.entries(headers)) {
    answer.headers.set(name, value);
  }
  answer.headers.append("Vary", "Accept");
  return answer;
}

export default {
  async fetch(request, env) {
    const url = new URL(request.url);
    if (url.pathname.endsWith(".md") || !prefersMarkdown(request)) {
      return varied(await env.ASSETS.fetch(request));
    }
    const page = await env.ASSETS.fetch(new Request(new URL(markdownPath(url.pathname), url), { method: request.method }));
    if (!page.ok) {
      return varied(await env.ASSETS.fetch(request));
    }
    return varied(page, { "Content-Type": "text/markdown; charset=utf-8" });
  },
};
