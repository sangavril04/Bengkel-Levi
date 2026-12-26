(function () {
  "use strict";

  var host = window.location.hostname;
  var production = {
    url: "https://mvslizfzblssgcwohuty.supabase.co",
    key: "sb_publishable_opVXSpTboiolnAHTKR0hcA_dB13jtfS"
  };
  var staging = {
    url: "https://adgsbqlhhpfilkzfskik.supabase.co",
    key: "sb_publishable_k7SmKkYZ1hdeYszmhOgDWA_MNgaU0us"
  };

  var isProduction =
    host === "bengkellevi.vercel.app" || host === "www.bengkellevi.vercel.app";
  var isStagingPreview =
    host === "bengkellevi-git-feat-migration-v0-5-draft.vercel.app" ||
    /^bengkellevi-[a-z0-9]+-sangavril\.vercel\.app$/.test(host);

  var config = isProduction ? production : isStagingPreview ? staging : null;

  if (!config) {
    window.__SUPABASE_CONFIG_ERROR__ =
      "Host tidak dikenal: " + host + ". Tidak ada fallback ke produksi.";

    document.addEventListener("DOMContentLoaded", function () {
      var message = document.createElement("main");
      message.setAttribute("role", "alert");
      message.style.cssText =
        "font-family:system-ui,sans-serif;max-width:40rem;margin:4rem auto;padding:1.5rem;line-height:1.5";
      message.textContent =
        "Host tidak dikenal. Konfigurasi Supabase tidak dimuat; tidak ada fallback ke produksi.";
      document.body.innerHTML = "";
      document.body.appendChild(message);
    });

    throw new Error("Host tidak dikenal: " + host);
  }

  window.SUPABASE_URL = config.url;
  window.SUPABASE_ANON_KEY = config.key;
  // Sitekey test resmi hanya untuk preview staging; produksi tidak memakai kunci tes.
  window.TURNSTILE_SITEKEY = isProduction ? "" : "1x00000000000000000000AA";
})();