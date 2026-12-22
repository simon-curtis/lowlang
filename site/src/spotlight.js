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

function visible(node) {
    const box = node.getBoundingClientRect();
    return box.bottom > 0 && box.top < innerHeight;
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
    fades = [...prose.children]
        .filter((node) => !lit.has(node) && visible(node))
        .map((node) =>
            node.animate([{}, { ...dimmed, offset: 0.1 }, { ...dimmed, offset: 0.6 }, {}], {
                duration: 1500,
                easing: "ease-in-out",
            }),
        );
}

function show() {
    requestAnimationFrame(spotlight);
}

addEventListener("hashchange", show);
addEventListener("load", show);
document.addEventListener("click", (event) => {
    const link = event.target.closest("a[href]");
    if (link?.hash && link.href === location.href) {
        show();
    }
});
