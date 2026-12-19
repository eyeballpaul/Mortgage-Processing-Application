const copyButton = document.getElementById("copy-support-reference");
const supportReference = document.getElementById("support-reference");
const copyStatus = document.getElementById("copy-support-status");

if (copyButton && supportReference && copyStatus && navigator.clipboard?.writeText) {
    copyButton.hidden = false;
    copyButton.addEventListener("click", async () => {
        try {
            await navigator.clipboard.writeText(supportReference.textContent);
            copyStatus.textContent = "Reference copied.";
        } catch {
            copyStatus.textContent = "Could not copy the reference. Select and copy it manually.";
        }
    });
}
