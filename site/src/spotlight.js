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

addEventListener("hashchange", spotlight);
addEventListener("load", () => {
    requestAnimationFrame(() => {
        spotlight();
        if (matchMedia("(prefers-reduced-motion: no-preference)").matches) {
            document.documentElement.style.scrollBehavior = "smooth";
        }
    });
});
document.addEventListener("click", (event) => {
    const link = event.target.closest("a[href]");
    if (link?.hash && link.href === location.href) {
        spotlight();
    }
});
