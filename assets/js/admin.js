import { createClient } from "https://esm.sh/@supabase/supabase-js@2.45.4";

(function () {
  "use strict";

  const loginSection = document.getElementById("login-section");
  const dashboard = document.getElementById("admin-dashboard");
  const loginForm = document.getElementById("login-form");
  const loginError = document.getElementById("login-error");
  const logoutButton = document.getElementById("logout");
  const bookingsBody = document.getElementById("bookings-body");
  const bookingsEmpty = document.getElementById("bookings-empty");
  const filterStatus = document.getElementById("filter-status");
  const phoneInput = document.getElementById("phone-input");
  const phoneSearch = document.getElementById("phone-search");
  const phoneHistory = document.getElementById("phone-history");

  if (!window.SUPABASE_URL || !window.SUPABASE_ANON_KEY) {
    if (loginError) {
      loginError.textContent = "Konfigurasi Supabase belum lengkap.";
      loginError.hidden = false;
    }
    return;
  }

  const supabase = createClient(
    window.SUPABASE_URL,
    window.SUPABASE_ANON_KEY,
    { auth: { persistSession: true, autoRefreshToken: true } }
  );

  const statusLabels = {
    pending: "Menunggu",
    confirmed: "Sudah dikonfirmasi"
  };

  const statusActions = {
    pending: [
      { action: "confirm", label: "Konfirmasi" },
      { action: "cancel", label: "Batal" }
    ],
    confirmed: [
      { action: "complete", label: "Selesai" },
      { action: "cancel", label: "Batal" }
    ]
  };

  function esc(value) {
    return String(value == null ? "" : value)
      .replace(/&/g, "&amp;")
      .replace(/</g, "&lt;")
      .replace(/>/g, "&gt;")
      .replace(/"/g, "&quot;")
      .replace(/'/g, "&#039;");
  }

  function waNumber(phone) {
    const digits = String(phone || "").replace(/[^0-9]/g, "");
    if (digits.startsWith("0")) return "62" + digits.slice(1);
    if (digits.startsWith("62")) return digits;
    return "62" + digits;
  }

  function formatPhone(phone) {
    const digits = waNumber(phone);
    if (digits.length === 12 && digits.startsWith("62")) {
      return "0" + digits.slice(2);
    }
    return "+" + digits;
  }

  function formatDate(value) {
    if (!value) return "-";
    const date = new Date(value + "T00:00:00+07:00");
    return Number.isNaN(date.getTime()) ? value : date.toLocaleDateString("id-ID", {
      day: "2-digit",
      month: "short",
      year: "numeric"
    });
  }

  function formatDateTime(value) {
    if (!value) return "-";
    const date = new Date(value);
    return Number.isNaN(date.getTime()) ? value : date.toLocaleString("id-ID", {
      day: "2-digit",
      month: "short",
      year: "numeric",
      hour: "2-digit",
      minute: "2-digit"
    });
  }

  function statusLabel(status) {
    return statusLabels[status] || status;
  }

  function showLogin() {
    loginSection.hidden = false;
    dashboard.hidden = true;
  }

  function showDashboard() {
    loginSection.hidden = true;
    dashboard.hidden = false;
  }

  function setLoginError(message) {
    if (!loginError) return;
    loginError.textContent = message || "";
    loginError.hidden = !message;
  }

  async function ensureRole(user) {
    const { data, error } = await supabase
      .from("staff_roles")
      .select("role")
      .eq("user_id", user.id)
      .maybeSingle();

    if (error) throw error;
    if (!data) throw new Error("Akun ini belum punya peran admin/owner di staff_roles.");
    return data.role;
  }

  async function loadBookings() {
    const { data, error } = await supabase.rpc("admin_bookings_v2");

    if (error) {
      bookingsBody.innerHTML = "";
      if (bookingsEmpty) {
        bookingsEmpty.hidden = false;
        bookingsEmpty.textContent = "Gagal memuat data: " + error.message;
      }
      return;
    }

    const filter = filterStatus ? filterStatus.value : "all";
    const rows = (data || []).filter(function (row) {
      if (filter === "all") return true;
      return row.booking_status === filter;
    });

    if (!rows.length) {
      bookingsBody.innerHTML = "";
      if (bookingsEmpty) {
        bookingsEmpty.hidden = false;
        bookingsEmpty.textContent = filter === "all"
          ? "Belum ada permintaan aktif."
          : "Belum ada permintaan dengan status ini.";
      }
      return;
    }

    if (bookingsEmpty) bookingsEmpty.hidden = true;
    bookingsBody.innerHTML = rows.map(function (row) {
      const waText = [
        "Haloo " + row.full_name + ",",
        "Ini Bengkel Levi. Konfirmasi untuk permintaan servis Anda:",
        "No. booking: " + row.id,
        "Status sekarang: " + statusLabel(row.booking_status),
        "Layanan: " + row.service,
        "Kendaraan: " + [row.make, row.model, row.year].filter(Boolean).join(" "),
        "Tanggal/jam: " + (row.service_date || "-") + " " + ((row.scheduled_at ? new Date(row.scheduled_at).toLocaleTimeString("id-ID") : "-")),
        "Catatan: " + (row.notes || "-"),
        "Silakan balas pesan ini untuk konfirmasi atau perubahan jadwal."
      ].join("\n");
      const waUrl = "https://wa.me/" + waNumber(row.phone_raw) + "?text=" + encodeURIComponent(waText);
      let actionsList = statusActions[row.booking_status] || [];
      if (row.booking_status === "confirmed" && row.needs_review) {
        actionsList = actionsList.concat([{ action: "no_show", label: "Tidak datang" }]);
      }
      const actions = actionsList.map(function (action) {
        return '<button type="button" class="admin-action" data-action="' + esc(action.action) +
          '" data-id="' + esc(row.id) + '" data-vehicle="' + esc(row.vehicle_id) +
          '" data-date="' + esc(row.service_date) + '">' + esc(action.label) + "</button>";
      }).join("");
      const statusCell = '<span class="status status-' + esc(row.booking_status) + '">' +
        esc(statusLabel(row.booking_status)) + "</span>" +
        (row.needs_review ? ' <span style="color:#b45309;font-weight:600;margin-left:.25rem;">Perlu diperiksa</span>' : "");

      return [
        "<tr>",
        "<td>" + esc(formatDateTime(row.created_at)) + "</td>",
        "<td>" + esc(row.full_name) + "<br><small>" + esc(formatPhone(row.phone_raw)) + "</small></td>",
        "<td>" + esc(row.service) + "<br><small>" + esc([row.make, row.model, row.year].filter(Boolean).join(" ") || "-") + "</small></td>",
        "<td>" + esc(formatDate(row.service_date)) + "<br><small>" + esc(row.scheduled_at ? new Date(row.scheduled_at).toLocaleTimeString("id-ID") : "-") + "</small></td>",
        "<td>" + statusCell + "</td>",
        "<td>" + actions + '<br><a class="admin-wa" href="' + esc(waUrl) + '" target="_blank" rel="noopener">Balasan WhatsApp</a></td>',
        "</tr>"
      ].join("");
    }).join("");
  }

  async function loadPhoneHistory() {
    if (!phoneInput || !phoneHistory) return;
    const phone = phoneInput.value.trim();
    if (!phone) {
      phoneHistory.textContent = "Masukkan nomor HP.";
      return;
    }

    const { data, error } = await supabase.rpc("staff_phone_history_v2", { p_phone: phone });
    if (error) {
      phoneHistory.textContent = "Gagal memuat riwayat: " + error.message;
      return;
    }
    phoneHistory.textContent = JSON.stringify(data, null, 2);
  }

  loginForm.addEventListener("submit", async function (event) {
    event.preventDefault();
    setLoginError("");

    const email = document.getElementById("email").value.trim();
    const password = document.getElementById("password").value;

    const { data, error } = await supabase.auth.signInWithPassword({ email: email, password: password });
    if (error) {
      setLoginError("Email atau password salah.");
      return;
    }

    try {
      await ensureRole(data.user);
      showDashboard();
      await loadBookings();
    } catch (err) {
      await supabase.auth.signOut();
      setLoginError(err.message || "Akun belum punya peran admin.");
    }
  });

  logoutButton.addEventListener("click", async function () {
    await supabase.auth.signOut();
    setLoginError("");
    showLogin();
  });

  const bookingsTable = document.getElementById("bookings-table");
  if (bookingsTable) {
    bookingsTable.addEventListener("click", async function (event) {
      const button = event.target.closest("[data-action]");
      if (!button) return;

      const action = button.getAttribute("data-action");
      const id = button.getAttribute("data-id");
      if (!id) return;

      if (action === "confirm") {
        const { error } = await supabase.rpc("confirm_booking_v2", { p_booking_id: id });
        if (error) alert("Gagal mengonfirmasi: " + error.message);
        else await loadBookings();
        return;
      }

      if (action === "cancel") {
        const reason = window.prompt("Alasan batal:");
        if (!reason) return;
        const { error } = await supabase.rpc("cancel_booking_staff_v2", {
          p_booking_id: id,
          p_reason: reason
        });
        if (error) alert("Gagal membatalkan: " + error.message);
        else await loadBookings();
        return;
      }

      if (action === "complete") {
        const vehicleId = button.getAttribute("data-vehicle");
        if (!vehicleId) {
          alert("Booking ini tidak punya vehicle.");
          return;
        }
        const serviceType = window.prompt("Jenis layanan:", "Perawatan & Servis Berkala");
        if (!serviceType) return;
        const serviceDate = window.prompt("Tanggal servis (YYYY-MM-DD):", button.getAttribute("data-date") || new Date().toISOString().slice(0, 10));
        if (!serviceDate) return;
        const odometerText = window.prompt("Odometer (opsional):", "");
        const costText = window.prompt("Biaya (Rp, opsional):", "");
        const { error } = await supabase.rpc("service_completion_v2", {
          p_booking_id: id,
          p_vehicle_id: vehicleId,
          p_service_date: serviceDate,
          p_service_type: serviceType,
          p_description: "Dikerjakan admin",
          p_odometer: odometerText ? Number(odometerText.replace(/[^0-9]/g, "")) || null : null,
          p_cost: costText ? Number(costText.replace(/[^0-9.-]/g, "")) || null : null
        });
        if (error) alert("Gagal menyelesaikan: " + error.message);
        else await loadBookings();
        return;
      }

      if (action === "no_show") {
        const reason = window.prompt("Alasan tidak datang:");
        if (!reason) return;
        if (!window.confirm("Catat tidak datang dan hapus booking? Tindakan ini tidak bisa dibatalkan.")) return;
        const { error } = await supabase.rpc("no_show_booking_staff_v2", {
          p_booking_id: id,
          p_reason: reason
        });
        if (error) alert("Gagal menandai tidak datang: " + error.message);
        else await loadBookings();
        return;
      }
    });
  }

  if (filterStatus) filterStatus.addEventListener("change", loadBookings);
  if (phoneSearch) phoneSearch.addEventListener("click", loadPhoneHistory);
  if (phoneInput) {
    phoneInput.addEventListener("keydown", function (event) {
      if (event.key === "Enter") {
        event.preventDefault();
        loadPhoneHistory();
      }
    });
  }

  supabase.auth.getSession().then(function (result) {
    const session = result && result.data ? result.data.session : result;
    if (session && session.user) {
      ensureRole(session.user).then(function () {
        showDashboard();
        return loadBookings();
      }).catch(function (err) {
        setLoginError(err.message || "Akun belum punya peran admin.");
        showLogin();
      });
    } else {
      showLogin();
    }
  });
})();