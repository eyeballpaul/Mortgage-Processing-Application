const saveAccountForm = document.getElementById("save-account-form");
if (saveAccountForm?.dataset.automatic === "true") {
    saveAccountForm.requestSubmit();
}
