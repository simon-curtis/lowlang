const root = document.documentElement;
const toggle = document.querySelector(".theme");
const colour = document.querySelector('meta[name="theme-color"]');

function show(light) {
    if (light) {
        root.dataset.theme = "light";
    } else {
        delete root.dataset.theme;
    }
    colour.content = getComputedStyle(root).getPropertyValue("--bg").trim();
    toggle.setAttribute("aria-pressed", String(light));
}

function remember(light) {
    try {
        if (light) {
            localStorage.setItem("theme", "light");
        } else {
            localStorage.removeItem("theme");
        }
    } catch {}
}

toggle.setAttribute("aria-pressed", String(root.dataset.theme === "light"));
toggle.addEventListener("click", () => {
    const light = root.dataset.theme !== "light";
    show(light);
    remember(light);
});
addEventListener("storage", (event) => {
    if (event.key === "theme") {
        show(event.newValue === "light");
    }
});
