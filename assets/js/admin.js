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
    menunggu: "Menunggu",
    belum_dikonfirmasi: "Belum dikonfirmasi",
    sudah_dikonfirmasi: "Sudah dikonfirmasi",
    sedang_dikerjakan: "Sedang dikerjakan",
    selesai: "Selesai",
    dibatalkan: "Dibatalkan"
  };

  const statusActions = {
    menunggu: [{ value: "belum_dikonfirmasi", label: "Tinjau" }],
    belum_dikonfirmasi: [
      { value: "sudah_dikonfirmasi", label: "Konfirmasi" },
      { value: "dibatalkan", label: "Batal" }
    ],
    sudah_dikonfirmasi: [
      { value: "sedang_dikerjakan", label: "Mulai" },
      { value: "dibatalkan", label: "Batal" }
    ],
    sedang_dikerjakan: [
      { value: "selesai", label: "Selesai" },
      { value: "dibatalkan", label: "Batal" }
    ],
    selesai: [],
    dibatalkan: []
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
    const { data, error } = await supabase
      .from("bookings")
      .select("*")
      .order("created_at", { ascending: false })
      .limit(100);

    if (error) {
      bookingsBody.innerHTML = "";
      if (bookingsEmpty) {
        bookingsEmpty.hidden = false;
        bookingsEmpty.textContent = "Gagal memuat data: " + error.message;
      }
      return;
    }

    const filter = filterStatus ? filterStatus.value : "all";
    const needsAction = function (row) {
      return (row.status === "menunggu" || row.status === "belum_dikonfirmasi")
        && Boolean(row.admin_alert_30_at || row.follow_up_admin_at);
    };
    const rows = (data || []).filter(function (row) {
      if (filter === "all") return true;
      if (filter === "needs_action") return needsAction(row);
      return row.status === filter;
    });

    if (!rows.length) {
      bookingsBody.innerHTML = "";
      if (bookingsEmpty) {
        bookingsEmpty.hidden = false;
        bookingsEmpty.textContent = filter === "needs_action"
          ? "Belum ada permintaan yang perlu tindakan."
          : "Belum ada permintaan.";
      }
      return;
    }

    if (bookingsEmpty) bookingsEmpty.hidden = true;
    bookingsBody.innerHTML = rows.map(function (row) {
      const waText = [
        "Haloo " + row.customer_name + ",",
        "Ini Bengkel Levi. Konfirmasi untuk permintaan servis Anda:",
        "No. booking: " + row.id,
        "Status sekarang: " + statusLabel(row.status),
        "Layanan: " + row.service,
        "Kendaraan: " + [row.vehicle_make, row.vehicle_model, row.vehicle_year].filter(Boolean).join(" "),
        "Tanggal/jam preferensi: " + (row.preferred_date || "-") + " " + (row.preferred_time || "-"),
        "Catatan: " + (row.notes || "-"),
        "Silakan balas pesan ini untuk konfirmasi atau perubahan jadwal."
      ].join("\n");
      const waUrl = "https://wa.me/" + waNumber(row.phone) + "?text=" + encodeURIComponent(waText);
      const actions = (statusActions[row.status] || []).map(function (action) {
        return '<button type="button" class="admin-action" data-status="' + esc(action.value) + '" data-id="' + esc(row.id) + '">' + esc(action.label) + "</button>";
      }).join("");
      const statusCell = '<span class="status status-' + esc(row.status) + '">' + esc(statusLabel(row.status)) + "</span>"
        + (needsAction(row) ? '<br><span class="status status-needs-action">Perlu tindakan</span>' : "");

      return [
        "<tr>",
        "<td>" + esc(formatDateTime(row.created_at)) + "</td>",
        "<td>" + esc(row.customer_name) + "<br><small>" + esc(formatPhone(row.phone)) + "</small></td>",
        "<td>" + esc(row.service) + "<br><small>" + esc([row.vehicle_make, row.vehicle_model, row.vehicle_year].filter(Boolean).join(" ") || "-") + "</small></td>",
        "<td>" + esc(formatDate(row.preferred_date)) + "<br><small>" + esc(row.preferred_time || "-") + "</small></td>",
        "<td>" + statusCell + "</td>",
                "<td>" + actions + '<br><a class="admin-wa" href="' + esc(waUrl) + '" target="_blank" rel="noopener">Balasan WhatsApp</a></td>',
        "</tr>"
      ].join("");
    }).join("");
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
      const button = event.target.closest("[data-status]");
      if (!button) return;

      const id = button.getAttribute("data-id");
      if (!id) return;

      const { data, error } = await supabase
        .from("bookings")
        .update({ status: button.getAttribute("data-status") })
        .eq("id", id)
        .select()
        .single();

      if (error) {
        alert("Gagal mengubah status: " + error.message);
        return;
      }

      await loadBookings();
    });
  }

  if (filterStatus) {
    filterStatus.addEventListener("change", loadBookings);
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