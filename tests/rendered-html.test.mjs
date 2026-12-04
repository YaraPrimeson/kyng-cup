import assert from "node:assert/strict";
import { readFile } from "node:fs/promises";
import test from "node:test";

async function render(pathname = "/") {
  const workerUrl = new URL("../dist/server/index.js", import.meta.url);
  workerUrl.searchParams.set("test", `${process.pid}-${Date.now()}`);
  const { default: worker } = await import(workerUrl.href);
  return worker.fetch(
    new Request(`http://localhost${pathname}`, { headers: { accept: "text/html" } }),
    { ASSETS: { fetch: async () => new Response("Not found", { status: 404 }) } },
    { waitUntil() {}, passThroughOnException() {} },
  );
}

test("server-renders the KYNG CUP landing page", async () => {
  const response = await render();
  assert.equal(response.status, 200);
  assert.match(response.headers.get("content-type") ?? "", /^text\/html\b/i);
  const html = await response.text();
  assert.match(html, /<title>KYNG CUP — More Than a Game<\/title>/i);
  assert.match(html, /More than a game\. A standard\./);
  assert.match(html, /Your next court/);
  assert.doesNotMatch(html, /href="\/tennis\/?"/i);
  assert.match(html, /href="\/padel\/?"/i);
  assert.match(html, /International padel tournaments/);
  assert.match(html, /brand-wordmark/);
  assert.match(html, /favicon\.png/);
  assert.doesNotMatch(html, /ball-mark/);
  assert.doesNotMatch(html, /codex-preview|Your site is taking shape/i);
});

test("hidden tennis redirects while the padel page stays available", async () => {
  const tennisResponse = await render("/tennis");
  assert.ok([307, 308].includes(tennisResponse.status));
  assert.equal(tennisResponse.headers.get("location"), "/padel/");
  const padelResponse = await render("/padel");
  assert.equal(padelResponse.status, 200);
  const padel = await padelResponse.text();
  assert.match(padel, /Built for/);
  assert.match(padel, /The padel experience/);
  assert.doesNotMatch(padel, /href="\/tennis\/?"/i);
});

test("top navigation keeps the current public page visible and marked", async () => {
  for (const [pathname, href] of [["/", "/"], ["/padel", "/padel/"], ["/gallery", "/gallery/"]]) {
    const response = await render(pathname);
    assert.equal(response.status, 200);
    const html = await response.text();
    const menu = html.match(/<nav aria-label="Main navigation">([\s\S]*?)<\/nav>/)?.[1];
    assert.ok(menu, "Main navigation is present");
    const active = Array.from(menu.matchAll(/<a href="([^"]+)" aria-current="page">/g), match => match[1]);
    assert.deepEqual(active, [href]);
    assert.equal(menu.includes('href="/tennis/"'), false);
  }
});

test("server-renders the four-language pair registration form", async () => {
  const response = await render("/register");
  assert.equal(response.status, 200);
  const html = await response.text();
  assert.match(html, /Your next match starts here/);
  assert.match(html, /Player 1/);
  assert.match(html, /Pair details/);
  assert.match(html, /Submit pair application/);
});

test("server-renders a private player account without demo identity or results", async () => {
  const response = await render("/profile");
  assert.equal(response.status, 200);
  const html = await response.text();
  assert.match(html, /My KYNG — Player profile/);
  assert.doesNotMatch(html, /Opening your account/);
  assert.match(html, /kv-account-placeholder/);
  assert.match(html, /KYNG CUP home/);
  assert.doesNotMatch(html, /Alex Kovalenko|alex@example.com|KYNG Autumn Open|15 побед/);
});

test("exports an authentication callback with no indexing and no referrer", async () => {
  const response = await render("/auth/callback");
  assert.equal(response.status, 200);
  const html = await response.text();
  assert.match(html, /Checking your link/);
  assert.match(html, /no-referrer/);
  assert.match(html, /noindex/);
});

test("ships live bracket and protected tournament controls", async () => {
  const [admin, bracket, home, upcoming, i18n, styles, sportPage, footer, exporter, register, migration, sportMigration, dateMigration, registrationMigration, resetMigration, flexibleMigration] = await Promise.all([
    readFile(new URL("../app/admin/page.tsx", import.meta.url), "utf8"),
    readFile(new URL("../app/bracket/page.tsx", import.meta.url), "utf8"),
    readFile(new URL("../app/page.tsx", import.meta.url), "utf8"),
    readFile(new URL("../app/upcoming-tournament.tsx", import.meta.url), "utf8"),
    readFile(new URL("../app/i18n.tsx", import.meta.url), "utf8"),
    readFile(new URL("../app/globals.css", import.meta.url), "utf8"),
    readFile(new URL("../app/sport-page.tsx", import.meta.url), "utf8"),
    readFile(new URL("../app/site-footer.tsx", import.meta.url), "utf8"),
    readFile(new URL("../scripts/export-pages.mjs", import.meta.url), "utf8"),
    readFile(new URL("../app/register/page.tsx", import.meta.url), "utf8"),
    readFile(new URL("../supabase/migrations/20260814190000_full_tournament_management.sql", import.meta.url), "utf8"),
    readFile(new URL("../supabase/migrations/20260818120000_add_tournament_sport.sql", import.meta.url), "utf8"),
    readFile(new URL("../supabase/migrations/20260818122000_add_tournament_end_date.sql", import.meta.url), "utf8"),
    readFile(new URL("../supabase/migrations/20260820071715_create_tournament_registrations.sql", import.meta.url), "utf8"),
    readFile(new URL("../supabase/migrations/20260902103000_add_reset_tournament_data.sql", import.meta.url), "utf8"),
    readFile(new URL("../supabase/migrations/20261011090000_flexible_tournament_formats.sql", import.meta.url), "utf8"),
  ]);

  const creator = await readFile(new URL("../app/admin/create-tournament.tsx", import.meta.url), "utf8");
  assert.match(creator, /create_tournament_setup/);
  assert.match(admin, /reset_match_result/);
  assert.doesNotMatch(admin, /ManualDraw/);
  assert.match(creator, /Publish on website/);
  assert.match(admin, /Update live score/);
  assert.match(admin, /onClick=\{\(\) => setShowCreate\(true\)\}/);
  assert.match(admin, /showCreate && !selected && canCreateTournament/);
  assert.match(admin, /const \[selectedId, setSelectedId\] = useState<string \| null>\(null\)/);
  assert.match(creator, /admin-action-bar/);
  assert.match(admin, /ends_at/);
  assert.match(admin, /matchesByRound/);
  assert.match(admin, /admin-round-group/);
  assert.match(admin, /RegistrationManager/);
  assert.match(admin, /rpc\("list_tournament_registrations", \{ p_tournament_id: selectedId \}\)/);
  assert.doesNotMatch(admin, /from\("tournament_registrations"\)\.select/);
  assert.match(admin, /from\("tournament_registrations"\)\.update/);
  assert.match(admin, /admin_notes: notes\.trim\(\) \|\| null/);
  assert.match(admin, /registration_status: registrationStatus/);
  assert.match(admin, /Open · accepting pairs/);
  assert.match(admin, /Waitlist only/);
  assert.match(admin, /Filter by status/);
  assert.match(admin, /Refresh applications/);
  assert.match(admin, /No applications match this filter\./);
  assert.doesNotMatch(admin, /tournament_registrations"\)\.delete/);
  assert.match(admin, /reset_tournament_data/);
  assert.match(admin, /Reset test data/);
  assert.match(resetMigration, /Only a tournament owner can reset tournament data/);
  assert.match(resetMigration, /delete from public\.tournament_registrations/);
  assert.match(resetMigration, /delete from public\.match_result_history/);
  assert.doesNotMatch(admin, /Create a new account|Forgot password\?/);
  assert.match(admin, /Incorrect login or password\./);
  assert.doesNotMatch(admin, /Activity log/);
  assert.match(bracket, /postgres_changes/);
  assert.match(bracket, /match-connector/);
  assert.match(bracket, /round-mobile-controls/);
  assert.match(bracket, /Champion/);
  assert.match(bracket, /BasementKing/);
  assert.match(bracket, /Basement King/);
  assert.match(bracket, /\["published", "live", "completed"\]/);
  assert.match(bracket, /<TournamentPicker.*archive=\{archive\}/);
  const picker = await readFile(new URL("../app/bracket/tournament-picker.tsx", import.meta.url), "utf8");
  assert.match(picker, /<details className="bracket-selector__archive"/);
  assert.doesNotMatch(bracket, /text\.matches/);
  assert.match(bracket, /\["Quarterfinal", "Semifinal", "Final"\]/);
  assert.doesNotMatch(bracket, /Quarterfinals|Semifinals/);
  assert.match(home, /key=\{language\}/);
  assert.match(home, /More than a game\. A standard\./);
  assert.match(home, /High-level play\. Uncompromising organization\. An experience worth repeating\./);
  assert.match(home, /Competition creates the moment\. Community gives it meaning\./);
  assert.match(home, /Thoughtful formats\. Attention to detail\. Strong players\./);
  assert.doesNotMatch(home, /One community\. Two ways to play\.|honest competition/);
  assert.match(upcoming, /t\("participate"\)/);
  assert.match(upcoming, /t\("joinWaitlist"\)/);
  assert.match(upcoming, /t\("registrationClosed"\)/);
  assert.match(upcoming, /\/register\/\?tournament=/);
  assert.match(upcoming, /registration_status/);
  assert.doesNotMatch(upcoming, /<button type="button">\{t\("participate"\)\}/);
  const publicTournaments = await readFile(new URL("../app/public-tournaments.ts", import.meta.url), "utf8");
  assert.match(publicTournaments, /starts_at,ends_at/);
  assert.match(upcoming, /upcoming-date-point/);
  assert.match(upcoming, /const isRange =/);
  assert.match(upcoming, /is-single-day/);
  assert.match(upcoming, /timeZone: "Europe\/Vienna"/);
  assert.match(upcoming, /if \(!upcoming.length\) return null/);
  assert.doesNotMatch(upcoming, /bracket_size/);
  assert.match(i18n, /localStorage\.setItem\(languageStorageKey/);
  assert.match(i18n, /Request a place/);
  assert.match(i18n, /joinWaitlist: "Join waitlist"/);
  assert.match(i18n, /registrationClosed: "Registration closed"/);
  assert.match(i18n, /"Semifinal": \{ uk: "Півфінал", de: "Halbfinale", ru: "Полуфинал" \}/);
  assert.match(i18n, /addEventListener\("storage"/);
  assert.doesNotMatch(styles, /\.language-select::after/);
  assert.match(styles, /kyng-universal-hero-v3\.webp/);
  assert.match(sportPage, /preview-connector/);
  assert.match(sportPage, /home-bracket-actions/);
  assert.match(sportPage, /\/register\/\?sport=\$\{sport\}/);
  assert.doesNotMatch(sportPage, /<button type="button">\{t\("participate"\)\}/);
  assert.match(sportPage, /Strong competition\. A community worth returning to\./);
  assert.match(sportPage, /Fast game\. Shared rhythm\./);
  assert.match(sportPage, /The match is only part of the experience\./);
  assert.match(sportPage, /Strong players\. Real competition\. Mutual respect\./);
  assert.match(sportPage, /Every detail considered\. Nothing left to chance\./);
  assert.match(sportPage, /Connections that begin on the court and continue beyond it\./);
  assert.match(sportPage, /principle-ball/);
  assert.doesNotMatch(sportPage, /principle-card|principle-number|100%/);
  assert.doesNotMatch(sportPage, /fair judging|Social by design|Closer court\. Bigger energy\./);
  assert.doesNotMatch(sportPage, /is-highlighted|className="preview-match is-live"/);
  assert.match(footer, /aria-label="Telegram"/);
  assert.match(footer, /aria-label="Instagram"/);
  assert.doesNotMatch(footer, /mailto:|t\("contact"\)/);
  assert.doesNotMatch(footer, /basePath}\/tennis|basePath}\/padel/);
  assert.doesNotMatch(exporter, /if\s*\(route === "\/"\)/);
  assert.doesNotMatch(exporter, /replace\(\/<script/);
  assert.match(exporter, /"\/register\/"/);
  assert.match(register, /function ContactFields/);
  assert.match(register, /function PairFields/);
  assert.match(register, /name="player_two_level"/);
  // Partner email submission is exercised through the real form in registration-ui.test.mjs.
  assert.match(register, /rules_privacy_accepted/);
  assert.doesNotMatch(register, /partner_consent/);
  assert.match(register, /marketing_opt_in/);
  assert.match(register, /registration_status/);
  assert.match(register, /en: \{/);
  assert.match(register, /uk: \{/);
  assert.match(register, /de: \{/);
  assert.match(register, /ru: \{/);
  assert.match(register, /from\("tournament_registrations"\)\.insert/);
  assert.match(register, /error\.code === "23505"/);
  assert.match(register, /error\.code === "23514"/);
  assert.match(register, /submissionState === "success"/);
  assert.match(register, /registration-success/);
  assert.match(admin, /delete_tournament/);
  assert.ok(admin.includes('if (!await confirm({ title: "Confirm permanent deletion"'));
  assert.ok(admin.includes("p_confirmation_name: tournament.name"));
  assert.match(migration, /enable row level security/i);
  assert.match(migration, /is_tournament_owner/);
  assert.match(migration, /activity_log/);
  assert.match(sportMigration, /tournaments_sport_check/);
  assert.match(sportMigration, /p_sport text/);
  assert.match(dateMigration, /add column if not exists ends_at timestamptz/);
  assert.match(dateMigration, /ends_at >= starts_at/);
  assert.match(registrationMigration, /create table public\.tournament_registrations/);
  assert.match(registrationMigration, /alter table public\.tournament_registrations enable row level security/);
  assert.match(registrationMigration, /Public submits registrations for available tournaments/);
  assert.match(registrationMigration, /Tournament admins read registrations/);
  assert.match(registrationMigration, /tournament_registrations_pair_emails_unique/);
  assert.match(registrationMigration, /grant insert \(/);
  assert.doesNotMatch(registrationMigration, /grant select on public\.tournament_registrations to anon/);
  assert.doesNotMatch(registrationMigration, /security definer/);
  assert.match(flexibleMigration, /create or replace function public\.create_flexible_tournament/);
  assert.match(flexibleMigration, /create or replace function public\.rebuild_playoff_bracket/);
  assert.match(flexibleMigration, /next_bracket_size/);
  assert.match(flexibleMigration, /Each group needs at least two pairs/);
});

test("organiser sign-in accepts a username without an email address", async () => {
  const response = await render("/admin");
  assert.equal(response.status, 200);
  // Access is checked on the client, so verify the actual form source too.
  const admin = await readFile(new URL("../app/admin/page.tsx", import.meta.url), "utf8");
  assert.match(admin, /type="text" value=\{login\}/);
  assert.match(admin, /functions\.invoke\("organizer-login"/);
  assert.doesNotMatch(admin, /signInWithPassword|\.in\("id", ids\)/);
  assert.match(admin, /rpc\("is_global_admin"\)/);
});
