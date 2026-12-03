"use strict";

/* 100% DE RÉUSSITE — application web connectée à Supabase. Les données métier sont enregistrées dans PostgreSQL et Supabase Storage. Le jeton de connexion utilise uniquement la session de l'onglet en cours. */

const CONFIG = window.SUPABASE_CONFIG || {};
const SUPABASE_URL = CONFIG.url || "";
const SUPABASE_ANON_KEY = CONFIG.anonKey || "";
const BUCKET = "school-documents";
const TERMS = ["1er trimestre", "2e trimestre", "3e trimestre"];
const SUBJECTS = [
  "Communication écrite",
  "Lecture",
  "Mathématiques",
  "PCT",
  "SVT",
  "Anglais",
  "Allemand",
  "Espagnol",
  "Économie",
  "Histoire-Géographie",
  "Philosophie",
  "Musique",
  "Sport",
  "Conduite",
];
const $ = (selector, parent = document) => parent.querySelector(selector);
const $$ = (selector, parent = document) =>
  Array.from(parent.querySelectorAll(selector));
const valueOf = (selector) => ($(selector)?.value || "").trim();
const setValue = (selector, value) => {
  const el = $(selector);
  if (el) el.value = value ?? "";
};
const setText = (selector, value) => {
  const el = $(selector);
  if (el) el.textContent = value ?? "";
};
const makeElement = (tag, cls, text) => {
  const el = document.createElement(tag);
  if (cls) el.className = cls;
  if (text !== undefined) el.textContent = String(text);
  return el;
};
const money = (value) =>
  new Intl.NumberFormat("fr-FR").format(Number(value) || 0) + " FCFA";
const dateFr = (value) => {
  if (!value) return "—";
  const d = new Date(String(value).length === 10 ? value + "T00:00:00" : value);
  return Number.isNaN(d.getTime())
    ? String(value)
    : new Intl.DateTimeFormat("fr-FR").format(d);
};
const safeName = (value) =>
  String(value || "fichier")
    .normalize("NFD")
    .replace(/[\u0300-\u036f]/g, "")
    .replace(/[^a-zA-Z0-9._-]/g, "-");
const esc = (value) =>
  String(value ?? "").replace(
    /[&<>"']/g,
    (c) =>
      ({ "&": "&amp;", "<": "&lt;", ">": "&gt;", '"': "&quot;", "'": "&#39;" }[
        c
      ])
  );

let db = null,
  currentUser = null,
  currentRole = null,
  currentStudent = null,
  libraryRows = [];
let authSubscription = null;

function toast(message, error = false) {
  const el = $("#toast");
  if (!el) return;
  el.textContent = message;
  el.style.background = error ? "#a83232" : "#123b70";
  el.classList.add("show");
  window.setTimeout(() => el.classList.remove("show"), 3600);
}
function authMessage(message, error = true) {
  const el = $("#auth-message");
  if (el) {
    el.textContent = message;
    el.style.color = error ? "#b13c3c" : "#13806c";
  }
}
function banner(message, state = "") {
  const el = $("#connection-banner");
  if (el) {
    el.textContent = message;
    el.className = "connection-banner " + state;
  }
}
function friendlyError(error) {
  const m = error?.message || "Une erreur inattendue est survenue.";
  if (/Invalid login credentials/i.test(m))
    return "Adresse e-mail ou mot de passe incorrect.";
  if (/Email not confirmed/i.test(m))
    return "Confirmez votre adresse e-mail avant de vous connecter.";
  if (/User already registered/i.test(m))
    return "Cette adresse e-mail possède déjà un compte.";
  if (/row-level security|permission denied/i.test(m))
    return "Accès refusé par les règles de sécurité. Vérifiez le script SQL et les droits de votre compte.";
  if (/Failed to fetch|NetworkError/i.test(m))
    return "Connexion impossible. Vérifiez Internet et la configuration Supabase.";
  return m;
}
async function action(button, fn) {
  if (button) {
    button.disabled = true;
    button.dataset.label = button.textContent;
    button.textContent = "Traitement…";
  }
  try {
    await fn();
  } catch (e) {
    console.error(e);
    toast(friendlyError(e), true);
  } finally {
    if (button) {
      button.disabled = false;
      button.textContent = button.dataset.label || button.textContent;
      delete button.dataset.label;
    }
  }
}
function showAuthMode(mode) {
  $("#login-form")?.classList.toggle("hidden", mode !== "login");
  $("#register-form")?.classList.toggle("hidden", mode !== "register");
  $("#password-recovery-form")?.classList.toggle("hidden", mode !== "recovery");
  $(".auth-tabs")?.classList.toggle("hidden", mode === "recovery");
  $("#show-login")?.classList.toggle("active", mode === "login");
  $("#show-register")?.classList.toggle("active", mode === "register");
  authMessage("");
}
function isAdmin() {
  return ["admin", "super_admin"].includes(currentRole);
}
function isSuperAdmin() {
  return currentRole === "super_admin";
}
function isStaff() {
  return ["teacher", "admin", "super_admin"].includes(currentRole);
}
function updateHeader() {
  const name =
    [currentUser?.first_name, currentUser?.last_name]
      .filter(Boolean)
      .join(" ") ||
    currentUser?.email ||
    "Utilisateur";
  setText("#topbar-name", name);
  setText(
    "#topbar-role",
    {
      student: "Élève",
      parent: "Parent / Tuteur",
      teacher: "Enseignant",
      admin: "Administrateur",
      super_admin: "Super administrateur",
    }[currentRole] ||
      currentRole ||
      ""
  );
  setText("#topbar-avatar", name.charAt(0).toUpperCase());
}
function showSignedOut() {
  currentUser = null;
  currentRole = null;
  currentStudent = null;
  $("#app-shell")?.classList.add("hidden");
  $("#auth-screen")?.classList.remove("hidden");
  showAuthMode("login");
}
async function fetchProfile(user) {
  const { data, error } = await db
    .from("profiles")
    .select("*")
    .eq("id", user.id)
    .single();
  if (error) throw error;
  return { ...data, email: user.email };
}
async function activateUser(user) {
  if (!user) {
    showSignedOut();
    return;
  }
  try {
    const profile = await fetchProfile(user);
    if (profile.account_status !== "active") {
      await db.auth.signOut();
      showSignedOut();
      authMessage("Ce compte est désactivé. Contactez l’administration.");
      return;
    }
    currentUser = profile;
    currentRole = profile.role;
    $("#auth-screen").classList.add("hidden");
    $("#app-shell").classList.remove("hidden");
    updateHeader();
    await startApplication();
    banner("Connexion sécurisée à Supabase active", "ok");
  } catch (e) {
    console.error(e);
    await db.auth.signOut();
    showSignedOut();
    authMessage(
      "Profil scolaire introuvable. Vérifiez que le script SQL a bien été exécuté."
    );
  }
}

async function registerAccount(event) {
  event.preventDefault();
  await action($('#register-form button[type="submit"]'), async () => {
    const first_name = valueOf("#register-firstname"),
      last_name = valueOf("#register-lastname"),
      email = valueOf("#register-email").toLowerCase(),
      password = $("#register-password").value,
      role = valueOf("#register-role") === "parent" ? "parent" : "student";
    if (!first_name || !last_name || password.length < 8)
      throw new Error(
        "Renseignez les informations et un mot de passe d’au moins 8 caractères."
      );
    const { data, error } = await db.auth.signUp({
      email,
      password,
      options: { data: { first_name, last_name, role } },
    });
    if (error) throw error;
    $("#register-form").reset();
    if (data.session) {
      await activateUser(data.user);
      toast("Compte créé.");
    } else {
      showAuthMode("login");
      authMessage(
        "Compte créé. Ouvrez le lien de confirmation envoyé par e-mail, puis connectez-vous.",
        false
      );
    }
  });
}
async function loginAccount(event) {
  event.preventDefault();
  await action($('#login-form button[type="submit"]'), async () => {
    const email = valueOf("#login-email").toLowerCase(),
      password = $("#login-password").value;
    if (!email || !password)
      throw new Error("Saisissez votre e-mail et votre mot de passe.");
    const { data, error } = await db.auth.signInWithPassword({
      email,
      password,
    });
    if (error) throw error;
    $("#login-form").reset();
    await activateUser(data.user);
  });
}
async function requestPasswordReset() {
  const email = valueOf("#login-email").toLowerCase();
  if (!email) {
    authMessage(
      "Saisissez d’abord votre adresse e-mail dans le formulaire de connexion."
    );
    return;
  }
  const { error } = await db.auth.resetPasswordForEmail(email, {
    redirectTo: window.location.href.split("#")[0],
  });
  if (error) throw error;
  authMessage("Un lien de réinitialisation a été envoyé par e-mail.", false);
}
async function completePasswordRecovery(event) {
  event.preventDefault();
  await action($('#password-recovery-form button[type="submit"]'), async () => {
    const password = valueOf("#recovery-password");
    if (password.length < 8)
      throw new Error("Le mot de passe doit contenir au moins 8 caractères.");
    const { error } = await db.auth.updateUser({ password });
    if (error) throw error;
    await db.auth.signOut();
    $("#password-recovery-form").reset();
    showSignedOut();
    authMessage("Mot de passe modifié. Vous pouvez vous connecter.", false);
  });
}
async function logout() {
  const { error } = await db.auth.signOut();
  if (error) throw error;
  showSignedOut();
  toast("Vous êtes déconnecté.");
}

function applyRoleNavigation() {
  const adminLink = $('.nav-link[data-view="dashboard-admin"]');
  if (adminLink) adminLink.classList.toggle("hidden", !isAdmin());
  const studentsLink = $('.nav-link[data-view="dashboard-eleves"]');
  if (studentsLink) studentsLink.classList.toggle("hidden", !isStaff());
  $$(".admin-only").forEach((el) => el.classList.toggle("hidden", !isAdmin()));
}
function navigateTo(name) {
  const panel = $("#view-" + name);
  if (!panel) return;
  if (name === "dashboard-admin" && !isAdmin()) return;
  if (name === "dashboard-eleves" && !isStaff()) return;
  $$(".view-panel").forEach((el) => el.classList.add("hidden"));
  panel.classList.remove("hidden");
  $$(".nav-link[data-view]").forEach((el) =>
    el.classList.toggle("active", el.dataset.view === name)
  );
  setText(
    "#current-page-title",
    $('.nav-link[data-view="' + name + '"]')?.textContent.trim() || name
  );
  $("#sidebar")?.classList.remove("open");
  window.scrollTo({ top: 0, behavior: "smooth" });
  if (name === "bulletin") void loadBulletin();
  if (name === "facturation") void loadPayments();
  if (name === "dashboard-admin" && isAdmin()) void loadAdmin();
  if (name === "nouvelle-inscription") void loadMyApplications();
  if (name === "promotion") void loadPromotions();
}

async function getMyStudent() {
  currentStudent = null;
  if (currentRole === "student") {
    const { data, error } = await db
      .from("students")
      .select("*")
      .eq("user_id", currentUser.id)
      .maybeSingle();
    if (error) throw error;
    currentStudent = data;
  } else if (currentRole === "parent") {
    const { data: links, error } = await db
      .from("parent_student_links")
      .select("student_id")
      .eq("parent_id", currentUser.id);
    if (error) throw error;
    if (links?.length) {
      const { data, error: studentError } = await db
        .from("students")
        .select("*")
        .in(
          "id",
          links.map((x) => x.student_id)
        )
        .order("last_name");
      if (studentError) throw studentError;
      currentStudent = data?.[0] || null;
    }
  }
}
async function renderProfile() {
  setValue("#profile-lastname", currentUser.last_name);
  setValue("#profile-firstname", currentUser.first_name);
  setValue("#profile-gender", currentUser.gender || "");
  setValue("#profile-birthdate", currentUser.birth_date || "");
  setValue("#profile-birthplace", currentUser.birth_place || "");
  setValue("#profile-phone", currentUser.phone || "");
  setValue("#profile-email", currentUser.email || "");
  setValue("#profile-address", currentUser.address || "");
  setValue("#profile-father", currentUser.father_name || "");
  setValue("#profile-mother", currentUser.mother_name || "");
  setText(
    "#profile-display-name",
    [currentUser.first_name, currentUser.last_name].filter(Boolean).join(" ") ||
      currentUser.email
  );
  setText(
    "#profile-display-id",
    "Identifiant : " + (currentUser.public_id || currentUser.id)
  );
  const box = $("#profile-photo-preview");
  if (box) {
    box.textContent = "👤";
    if (currentUser.avatar_path) {
      const { data, error } = await db.storage
        .from(BUCKET)
        .createSignedUrl(currentUser.avatar_path, 1800);
      if (!error) {
        const img = makeElement("img");
        img.src = data.signedUrl;
        img.alt = "Photo de profil";
        box.replaceChildren(img);
      }
    }
  }
}
async function saveProfile(event) {
  event.preventDefault();
  await action($('#personal-profile-form button[type="submit"]'), async () => {
    const updates = {
      first_name: valueOf("#profile-firstname"),
      last_name: valueOf("#profile-lastname"),
      gender: valueOf("#profile-gender") || null,
      birth_date: valueOf("#profile-birthdate") || null,
      birth_place: valueOf("#profile-birthplace") || null,
      phone: valueOf("#profile-phone") || null,
      address: valueOf("#profile-address") || null,
      father_name: valueOf("#profile-father") || null,
      mother_name: valueOf("#profile-mother") || null,
    };
    const { data, error } = await db
      .from("profiles")
      .update(updates)
      .eq("id", currentUser.id)
      .select()
      .single();
    if (error) throw error;
    currentUser = { ...currentUser, ...data };
    updateHeader();
    await renderProfile();
    setText("#profile-status", "Profil enregistré dans Supabase.");
    toast("Profil mis à jour.");
  });
}
async function saveProfilePhoto(event) {
  const file = event.target.files?.[0];
  if (!file) return;
  if (!file.type.startsWith("image/") || file.size > 5 * 1024 * 1024) {
    toast("Choisissez une image de 5 Mo maximum.", true);
    event.target.value = "";
    return;
  }
  await action(null, async () => {
    const path = `${currentUser.id}/profile/${crypto.randomUUID()}-${safeName( file.name )}`;
    const { error: upError } = await db.storage
      .from(BUCKET)
      .upload(path, file, { contentType: file.type, upsert: false });
    if (upError) throw upError;
    const { data, error } = await db
      .from("profiles")
      .update({ avatar_path: path })
      .eq("id", currentUser.id)
      .select()
      .single();
    if (error) throw error;
    currentUser = { ...currentUser, ...data };
    await renderProfile();
    toast("Photo enregistrée dans Supabase Storage.");
  });
  event.target.value = "";
}

let classRows = [];
async function loadClasses() {
  const { data, error } = await db
    .from("school_classes")
    .select("name,level,sort_order")
    .order("sort_order");
  if (error) throw error;
  classRows = data || [];
  [
    "#schedule-class",
    "#new-class",
    "#promotion-class",
    "#schedule-admin-class",
  ].forEach((sel) => {
    const el = $(sel);
    if (!el) return;
    const old = el.value;
    el.replaceChildren();
    const first = makeElement(
      "option",
      "",
      sel === "#schedule-class"
        ? "Choisir une classe"
        : "Sélectionner une classe"
    );
    first.value = "";
    el.append(first);
    const groups = new Map();
    classRows.forEach((x) => {
      if (!groups.has(x.level)) groups.set(x.level, []);
      groups.get(x.level).push(x);
    });
    groups.forEach((rows, level) => {
      const group = makeElement("optgroup");
      group.label = level;
      rows.forEach((x) => {
        const op = makeElement("option", "", x.name);
        op.value = x.name;
        group.append(op);
      });
      el.append(group);
    });
    if (classRows.some((x) => x.name === old)) el.value = old;
  });
}
async function loadDashboardStats() {
  if (!isStaff()) return;
  const { data: students, error } = await db
    .from("students")
    .select("id,gender,class_name,status");
  if (error) throw error;
  const active = (students || []).filter((x) => x.status === "active");
  const { count: teachers, error: te } = await db
    .from("school_staff")
    .select("id", { count: "exact", head: true })
    .eq("position", "Enseignant")
    .eq("is_active", true);
  if (te) throw te;
  const { count: classes, error: ce } = await db
    .from("school_classes")
    .select("id", { count: "exact", head: true });
  if (ce) throw ce;
  setText("#admin-student-count", active.length);
  setText("#student-total-big", active.length);
  setText("#teacher-count", teachers || 0);
  setText("#class-count", classes || 0);
  setText("#boys-total", active.filter((x) => x.gender === "Masculin").length);
  setText("#girls-total", active.filter((x) => x.gender === "Féminin").length);
  const body = $("#class-stats-body");
  if (body) {
    body.replaceChildren();
    classRows.forEach((cl, i) => {
      const rows = active.filter((s) => s.class_name === cl.name);
      const tr = document.createElement("tr");
      [
        cl.name,
        rows.filter((x) => x.gender === "Masculin").length,
        rows.filter((x) => x.gender === "Féminin").length,
        rows.length,
      ].forEach((v) => tr.append(makeElement("td", "", v)));
      body.append(tr);
    });
    const total = document.createElement("tr");
    [
      "TOTAL",
      active.filter((x) => x.gender === "Masculin").length,
      active.filter((x) => x.gender === "Féminin").length,
      active.length,
    ].forEach((v) => total.append(makeElement("th", "", v)));
    $("#class-stats-foot")?.replaceChildren(total);
  }
}

async function loadAnnouncements() {
  const { data, error } = await db
    .from("announcements")
    .select("id,title,body,published_at")
    .eq("is_published", true)
    .order("published_at", { ascending: false })
    .limit(30);
  if (error) throw error;
  const home = $("#home-announcements"),
    list = $("#announcements-list");
  home?.replaceChildren();
  list?.replaceChildren();
  if (!data?.length) {
    home?.append(makeElement("p", "muted", "Aucune annonce publiée."));
    list?.append(makeElement("p", "muted", "Aucune annonce publiée."));
    return;
  }
  data.slice(0, 3).forEach((row) => {
    if (!home) return;
    const item = makeElement("div", "compact-item");
    item.append(makeElement("span", "compact-dot"));
    const content = makeElement("div");
    content.append(
      makeElement("strong", "", row.title),
      makeElement("small", "", row.body)
    );
    item.append(content);
    home.append(item);
  });
  data.forEach((row) => {
    if (!list) return;
    const card = makeElement("article", "announcement-card"),
      date = makeElement("div", "announcement-date"),
      published = new Date(row.published_at || row.created_at);
    date.append(
      makeElement("strong", "", String(published.getDate()).padStart(2, "0")),
      makeElement(
        "small",
        "",
        new Intl.DateTimeFormat("fr-FR", { month: "short" })
          .format(published)
          .toUpperCase()
      )
    );
    const content = makeElement("div");
    content.append(
      makeElement("h3", "", row.title),
      makeElement("p", "", row.body)
    );
    card.append(date, content);
    list.append(card);
  });
}

async function loadLibrary() {
  const { data, error } = await db
    .from("library_books")
    .select("*")
    .eq("is_active", true)
    .order("title");
  if (error) throw error;
  libraryRows = data || [];
  renderLibrary();
}
function renderLibrary() {
  const container = $("#library-grid");
  if (!container) return;
  const q = valueOf("#book-search").toLocaleLowerCase("fr"),
    category = valueOf("#book-filter") || "Toutes";
  container.replaceChildren();
  const rows = libraryRows.filter(
    (b) =>
      (category === "Toutes" || b.subject === category) &&
      `${b.title} ${b.author || ""} ${b.subject || ""}`
        .toLocaleLowerCase("fr")
        .includes(q)
  );
  if (!rows.length) { 

    container.append(makeElement("p", "muted", "
                                       makeElement("p", "", m.message)
    );
    container.append(card);
  });
}

async function startApplication() {
  applyRoleNavigation();
  updateHeader();
  setValue("#payment-date", new Date().toISOString().slice(0, 10));
  await Promise.all([renderProfile(), loadClasses(), getMyStudent()]);
  const jobs = [
    loadAnnouncements(),
    loadLibrary(),
    loadNews(),
    loadPayments(),
    loadBulletin(),
    loadTimetable(),
    loadMyApplications(),
    loadPromotions(),
  ];
  const results = await Promise.allSettled(jobs);
  results
    .filter((x) => x.status === "rejected")
    .forEach((x) => {
      console.error(x.reason);
      toast(friendlyError(x.reason), true);
    });
  if (isStaff()) await Promise.allSettled([loadDashboardStats()]);
  if (isAdmin()) await loadAdmin().catch((e) => toast(friendlyError(e), true));
  setText("#footer-year", new Date().getFullYear());
  navigateTo("accueil");
}

function bindEvents() {
  $("#show-login")?.addEventListener("click", () => showAuthMode("login"));
  $("#show-register")?.addEventListener("click", () =>
    showAuthMode("register")
  );
  $("#login-form")?.addEventListener("submit", loginAccount);
  $("#register-form")?.addEventListener("submit", registerAccount);
  $("#forgot-password")?.addEventListener(
    "click",
    () => void action(null, requestPasswordReset)
  );
  $("#password-recovery-form")?.addEventListener(
    "submit",
    completePasswordRecovery
  );
  $("#logout-button")?.addEventListener(
    "click",
    () => void action(null, logout)
  );
  $("#personal-profile-form")?.addEventListener("submit", saveProfile);
  $("#profile-photo")?.addEventListener("change", saveProfilePhoto);
  $("#new-student-form")?.addEventListener("submit", submitNewStudent);
  $("#promotion-form")?.addEventListener("submit", submitPromotion);
  $("#payment-form")?.addEventListener("submit", submitPayment);
  $("#contact-form")?.addEventListener("submit", submitContact);
  $("#teacher-form")?.addEventListener("submit", addTeacher);
  $("#announcement-form")?.addEventListener("submit", publishAnnouncement);
  $("#grade-form")?.addEventListener("submit", submitGrade);
  $("#schedule-form")?.addEventListener("submit", submitTimetable);
  $("#book-form")?.addEventListener("submit", addBook);
  $("#news-form")?.addEventListener("submit", publishNews);
  $("#book-search")?.addEventListener("input", renderLibrary);
  $("#book-filter")?.addEventListener("change", renderLibrary);
  $("#schedule-class")?.addEventListener(
    "change",
    () => void loadTimetable().catch((e) => toast(friendlyError(e), true))
  );
  $("#report-term")?.addEventListener(
    "change",
    () => void loadBulletin().catch((e) => toast(friendlyError(e), true))
  );
  $("#refresh-admin")?.addEventListener(
    "click",
    () => void loadAdmin().catch((e) => toast(friendlyError(e), true))
  );
  $$(".nav-link[data-view]").forEach((b) =>
    b.addEventListener("click", () => navigateTo(b.dataset.view))
  );
  $$("[data-go]").forEach((b) =>
    b.addEventListener("click", () => navigateTo(b.dataset.go))
  );
  $("#menu-toggle")?.addEventListener("click", () =>
    $("#sidebar")?.classList.toggle("open")
  );
}

async function initialize() {
  bindEvents();
  if (!window.supabase?.createClient) {
    banner("Client Supabase introuvable", "error");
    authMessage(
      "Impossible de charger la bibliothèque Supabase. Vérifiez Internet."
    );
    return;
  }
  if (
    !SUPABASE_URL ||
    !SUPABASE_ANON_KEY ||
    SUPABASE_URL.includes("VOTRE-PROJET") ||
    SUPABASE_ANON_KEY.includes("VOTRE_CLE")
  ) {
    banner("Configuration Supabase à compléter", "error");
    authMessage(
      "Le site est prêt. Renseignez le Project URL et la clé publishable de votre projet dans supabase-config.js."
    );
    return;
  }
  db = window.supabase.createClient(SUPABASE_URL, SUPABASE_ANON_KEY, {
    auth: {
      persistSession: false,
      autoRefreshToken: true,
      detectSessionInUrl: true,
    },
  });
  const { data, error } = await db.auth.getSession();
  if (error) throw error;
  banner("Connexion au serveur Supabase établie", "ok");
  if (window.location.hash.includes("type=recovery")) {
    showSignedOut();
    showAuthMode("recovery");
    authMessage("Choisissez votre nouveau mot de passe.", false);
     return;
    }
    if (event === "SIGNED_OUT") {
      showSignedOut();
      return;
    }
    if (
      event === "SIGNED_IN" &&
      session?.user &&
      currentUser?.id !== session.user.id
    )
      Promise.resolve().then(() => activateUser(session.user));
  });
  authSubscription = listener?.subscription;
}

document.addEventListener("DOMContentLoaded", () =>
  initialize().catch((e) => {
    console.error(e);
    banner("Erreur de connexion", "error");
    authMessage(friendlyError(e));
  })
);
