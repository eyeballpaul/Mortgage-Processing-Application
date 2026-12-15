(() => {
    const notice = document.getElementById("slow-navigation-notice");
    if (!notice) {
        return;
    }

    const delayMilliseconds = 1200;
    const pendingTimers = new Set();

    const scheduleNotice = event => {
        const timer = window.setTimeout(() => {
            pendingTimers.delete(timer);
            if (!event.defaultPrevented) {
                notice.hidden = false;
            }
        }, delayMilliseconds);
        pendingTimers.add(timer);
    };

    document.addEventListener("click", event => {
        if (event.button !== 0 || event.metaKey || event.ctrlKey || event.shiftKey || event.altKey) {
            return;
        }

        const link = event.target instanceof Element ? event.target.closest("a[href]") : null;
        if (!link || link.hasAttribute("download")) {
            return;
        }

        const target = link.getAttribute("target");
        if (target && target.toLowerCase() !== "_self") {
            return;
        }

        const destination = new URL(link.href, window.location.href);
        if (!["http:", "https:"].includes(destination.protocol)) {
            return;
        }

        if (destination.href === window.location.href ||
            (destination.origin === window.location.origin &&
                destination.pathname === window.location.pathname &&
                destination.search === window.location.search &&
                destination.hash)) {
            return;
        }

        scheduleNotice(event);
    });

    document.addEventListener("submit", event => {
        const form = event.target;
        if (!(form instanceof HTMLFormElement) ||
            form.method.toLowerCase() === "dialog" ||
            (form.target && form.target.toLowerCase() !== "_self")) {
            return;
        }

        scheduleNotice(event);
    });

    window.addEventListener("pageshow", () => {
        pendingTimers.forEach(timer => window.clearTimeout(timer));
        pendingTimers.clear();
        notice.hidden = true;
    });
})();
