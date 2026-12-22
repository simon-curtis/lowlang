const prose = document.querySelector(".prose");
const dimmed = { opacity: 0.2 };
let fades = [];

function level(node) {
    return /^H[1-6]$/.test(node.tagName) ? Number(node.tagName[1]) : Infinity;
}

function section(target) {
    let block = target;
    while (block.parentElement !== prose) {
        block = block.parentElement;
    }
    const nodes = new Set([block]);
    if (level(block) === Infinity) {
        return nodes;
    }
    for (let next = block.nextElementSibling; next && level(next) > level(block); next = next.nextElementSibling) {
        nodes.add(next);
    }
    return nodes;
}

function settled(then) {
    let position = scrollY;
    let still = performance.now();
    const watch = (now) => {
        if (scrollY !== position) {
            position = scrollY;
            still = now;
        }
        if (now - still < 100) {
            requestAnimationFrame(watch);
        } else {
            then();
        }
    };
    requestAnimationFrame(watch);
}

function spotlight() {
    const target = document.getElementById(decodeURIComponent(location.hash.slice(1)));
    if (!target || target === prose || !prose?.contains(target)) {
        return;
    }
    const lit = section(target);
    for (const fade of fades) {
        fade.cancel();
    }
    const current = [...prose.children]
        .filter((node) => !lit.has(node))
        .map((node) =>
            node.animate([dimmed, { ...dimmed, offset: 0.4, easing: "ease-in-out" }, {}], { duration: 800 }),
        );
    fades = current;
    for (const fade of current) {
        fade.pause();
    }
    settled(() => {
        if (fades === current) {
            for (const fade of current) {
                fade.play();
            }
        }
    });
}

function glide(target, start) {
    const end = scrollY;
    const reach = innerHeight * 1.5;
    const distance = Math.max(-reach, Math.min(reach, start - end));
    const began = performance.now();
    const stop = new AbortController();
    for (const input of ["wheel", "touchstart", "pointerdown", "keydown"]) {
        addEventListener(input, () => stop.abort(), { passive: true, signal: stop.signal });
    }
    const step = (now) => {
        if (stop.signal.aborted) {
            return;
        }
        const left = 1 - Math.max(0, now - began) / 400;
        if (left > 0) {
            scrollTo(scrollX, end + distance * left ** 3);
            requestAnimationFrame(step);
        } else {
            target.scrollIntoView();
            stop.abort();
        }
    };
    scrollTo(scrollX, end + distance);
    requestAnimationFrame(step);
}

function follow(event) {
    const link = event.target.closest("a[href]");
    const modified = event.ctrlKey || event.metaKey || event.shiftKey || event.altKey;
    if (!link?.hash || link.target || modified || event.defaultPrevented) {
        return;
    }
    const target = document.getElementById(decodeURIComponent(link.hash.slice(1)));
    if (!prose?.contains(target) || link.href.split("#")[0] !== location.href.split("#")[0]) {
        return;
    }
    event.preventDefault();
    const start = scrollY;
    const repeated = link.href === location.href;
    location.assign(link.href);
    if (matchMedia("(prefers-reduced-motion: no-preference)").matches) {
        glide(target, start);
    }
    if (repeated) {
        spotlight();
    }
}

addEventListener("hashchange", spotlight);
addEventListener("load", () => requestAnimationFrame(spotlight));
document.addEventListener("click", follow);
