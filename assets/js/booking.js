import { createClient } from "https://esm.sh/@supabase/supabase-js@2.45.4";

(function () {
  "use strict";

  const form = document.getElementById("booking-form");
  const errorBox = document.getElementById("form-error");
  const successBox = document.getElementById("booking-success");
  const submitButton = document.getElementById("submit-button");
  const submitLabel = submitButton ? submitButton.innerHTML : "";
  const waNumber = "6287811128333";

  if (!window.SUPABASE_URL || !window.SUPABASE_ANON_KEY) {
    if (errorBox) {
      errorBox.textContent = "Konfigurasi Supabase belum lengkap. Hubungi admin bengkel.";
      errorBox.hidden = false;
    }
    return;
  }

  const supabase = createClient(
    window.SUPABASE_URL,
    window.SUPABASE_ANON_KEY,
    { auth: { persistSession: false } }
  );

  const privacyNoticeVersion = "v1";
  const idempotencyKey = (window.crypto && crypto.randomUUID)
    ? crypto.randomUUID()
    : String(Date.now()) + "-" + Math.random().toString(16).slice(2);

  let turnstileToken = "";
  let turnstileWidget = null;

  function setSubmitEnabled(enabled) {
    if (submitButton) submitButton.disabled = !enabled;
  }

  function onTurnstileSuccess(token) {
    turnstileToken = token;
    setSubmitEnabled(true);
  }

  function onTurnstileError() {
    turnstileToken = "";
    setSubmitEnabled(false);
  }

  function initTurnstile() {
    if (!window.turnstile) {
      setTimeout(initTurnstile, 100);
      return;
    }
    const container = document.getElementById("turnstile-container");
    if (!container) return;
    if (!window.TURNSTILE_SITEKEY) {
      showError("Turnstile belum dikonfigurasi untuk host ini.");
      setSubmitEnabled(false);
      return;
    }
    turnstileWidget = window.turnstile.render(container, {
      sitekey: window.TURNSTILE_SITEKEY,
      callback: onTurnstileSuccess,
      "expired-callback": onTurnstileError,
      "error-callback": onTurnstileError,
    });
    setSubmitEnabled(false);
  }

  initTurnstile();

  function statusUrl(ref, token) {
    return "booking-status.html#ref=" + encodeURIComponent(ref)
      + "&token=" + encodeURIComponent(token);
  }

  function showError(message) {
    if (!errorBox) return;
    errorBox.textContent = message;
    errorBox.hidden = false;
  }

  function clearError() {
    if (!errorBox) return;
    errorBox.textContent = "";
    errorBox.hidden = true;
  }

  function normalizePhone(value) {
    let phone = String(value || "").replace(/[^0-9]/g, "");
    if (phone.startsWith("0")) return "62" + phone.slice(1);
    if (!phone.startsWith("62")) phone = "62" + phone;
    return phone;
  }

  function toWaNumber(phone) {
    const digits = String(phone || "").replace(/[^0-9]/g, "");
    if (digits.startsWith("0")) return "62" + digits.slice(1);
    if (digits.startsWith("62")) return digits;
    return "62" + digits;
  }

  function localDateOffset(days) {
    const date = new Date();
    date.setDate(date.getDate() + days);
    const offset = date.getTimezoneOffset() * 60000;
    return new Date(date - offset).toISOString().slice(0, 10);
  }

  form.addEventListener("submit", async function (event) {
    event.preventDefault();
    clearError();

    if (!form.checkValidity()) {
      form.reportValidity();
      showError("Mohon isi semua bagian yang wajib. Catatan tidak wajib.");
      return;
    }

    const data = new FormData(form);
    const payload = {
      customer_name: String(data.get("customer_name") || "").trim(),
      phone: normalizePhone(data.get("phone")),
      vehicle_make: String(data.get("vehicle_make") || "").trim() || null,
      vehicle_model: String(data.get("vehicle_model") || "").trim() || null,
      vehicle_year: data.get("vehicle_year") ? Number(data.get("vehicle_year")) : null,
      service: String(data.get("service") || "").trim(),
      service_date: data.get("preferred_date") || null,
      preferred_time: data.get("preferred_time") || null,
      notes: String(data.get("notes") || "").trim() || null,
      website: String(data.get("website") || "").trim(),
      consent: data.get("consent") === "on",
      privacy_notice_version: privacyNoticeVersion,
      privacy_acknowledged: data.get("consent") === "on",
      idempotency_key: idempotencyKey
    };

    if (payload.website) {
      showError("Formulir tidak dapat diproses.");
      return;
    }

    if (payload.preferred_date && (payload.preferred_date < localDateOffset(0) || payload.preferred_date > localDateOffset(90))) {
      showError("Tanggal preferensi harus hari ini hingga 90 hari ke depan.");
      return;
    }
    if (payload.preferred_time && (payload.preferred_time < "08:00" || payload.preferred_time > "17:00")) {
      showError("Jam layanan antara 08:00 dan 17:00.");
      return;
    }
    if (payload.vehicle_year && (!Number.isInteger(payload.vehicle_year) || payload.vehicle_year < 1950 || payload.vehicle_year > new Date().getFullYear() + 1)) {
      showError("Tahun kendaraan tidak valid.");
      return;
    }

    submitButton.disabled = true;
    submitButton.textContent = "Mengirim...";

    try {
      if (!turnstileToken) {
        showError("Selesaikan verifikasi Turnstile terlebih dahulu.");
        return;
      }

      const { data: result, error } = await supabase.functions.invoke("create-booking", {
        body: { p: payload, turnstile_token: turnstileToken },
      });
      turnstileToken = "";
      if (turnstileWidget && window.turnstile) window.turnstile.reset(turnstileWidget);
      setSubmitEnabled(false);
      if (error) {
        let safe = "Gagal mengirim permintaan. Coba lagi atau hubungi WhatsApp.";
        try {
          const ctx = error.context;
          if (ctx && typeof ctx.text === "function") {
            const body = await ctx.text();
            if (body) {
              try {
                const parsed = JSON.parse(body);
                safe = parsed.error || safe;
              } catch {
                safe = body.slice(0, 300);
              }
            }
          }
        } catch {
          // Keep safe fallback.
        }
        if (safe.indexOf("Kuota harian") !== -1) {
          throw new Error("Kuota permintaan hari ini sudah penuh. Silakan hubungi WhatsApp atau coba lagi besok.");
        }
        if (safe.indexOf("Batas 5 permintaan") !== -1) {
          throw new Error("Anda sudah mengirim 5 permintaan hari ini. Tunggu konfirmasi atau hubungi WhatsApp.");
        }
        throw new Error(safe);
      }

      const bookingId = result && result.booking_id ? String(result.booking_id) : "";
      const token = result && result.token
        ? String(result.token)
        : (sessionStorage.getItem("bl_token") || "");
      if (bookingId && token) {
        sessionStorage.setItem("bl_token", token);
        window.location.assign(statusUrl(bookingId, token));
        return;
      }

      showError("Permintaan sudah dikirim, tapi tautan status belum lengkap. Hubungi bengkel dan siapkan nomor referensi Anda.");
    } catch (err) {
      showError(err.message || "Gagal mengirim permintaan. Coba lagi atau hubungi WhatsApp.");
    } finally {
      submitButton.disabled = false;
      submitButton.innerHTML = submitLabel;
    }
  });

  const dateInput = form.querySelector('input[name="preferred_date"]');
  if (dateInput) {
    dateInput.min = localDateOffset(0);
    dateInput.max = localDateOffset(90);
  }

  const timeInput = form.querySelector('input[name="preferred_time"]');
  if (timeInput) {
    timeInput.min = "08:00";
    timeInput.max = "17:00";
    timeInput.step = 900;
  }

  const yearInput = form.querySelector('input[name="vehicle_year"]');
  if (yearInput) {
    yearInput.min = "1950";
    yearInput.max = String(new Date().getFullYear() + 1);
  }
})();