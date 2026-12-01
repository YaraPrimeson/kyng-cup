"use client";

import { useState, type FormEvent } from "react";
import { supabase } from "@/lib/supabase";
import { useAdminUI } from "./admin-ui";

type Props = { tournamentId: string; knockout: boolean; onSaved: () => void };
const drawNotice = "The knockout draw and its schedule will be rebuilt.";

export function RemovePair({ tournamentId, knockout, onSaved, pair }: Props & { pair: { id: string; name: string } }) {
  const { t, confirm } = useAdminUI();
  const [busy, setBusy] = useState(false);
  const [error, setError] = useState("");
  async function remove() {
    if (busy || !await confirm({ title: t("Remove pair") + ": " + pair.name, detail: t(knockout ? drawNotice : "The pair and its scheduled group matches will be removed. Its application will return to review."), action: t("Remove pair"), danger: true })) return;
    setBusy(true); setError("");
    try {
      const { error } = await supabase.rpc("manage_tournament_pair", { p_tournament_id: tournamentId, p_pair_id: pair.id });
      if (error) throw error;
      onSaved();
    } catch (cause) { setError(cause instanceof Error ? cause.message : String((cause as { message?: string }).message ?? cause)); }
    finally { setBusy(false); }
  }
  return <div className="admin-pair-editor"><button type="button" className="admin-button is-danger" disabled={busy} onClick={() => void remove()}>{t(busy ? "Saving…" : "Remove pair")}</button>{error && <p role="alert">{t(error)}</p>}</div>;
}

export function AddPair({ tournamentId, knockout, groups, onSaved }: Props & { groups: { id: string; code: string }[] }) {
  const { t, confirm } = useAdminUI();
  const [open, setOpen] = useState(false);
  const [busy, setBusy] = useState(false);
  const [error, setError] = useState("");
  async function submit(event: FormEvent<HTMLFormElement>) {
    event.preventDefault(); if (busy) return;
    const form = event.currentTarget;
    const data = new FormData(form);
    if (knockout && !await confirm({ title: t("Add pair"), detail: t(drawNotice), action: t("Add pair") })) return;
    setBusy(true); setError("");
    try {
      const { error } = await supabase.rpc("manage_tournament_pair", { p_tournament_id: tournamentId, p_name: String(data.get("name")).trim(), p_player_one: String(data.get("one")).trim(), p_player_two: String(data.get("two")).trim(), p_group_id: data.get("group") || null });
      if (error) throw error;
      form.reset(); setOpen(false); onSaved();
    } catch (cause) { setError(cause instanceof Error ? cause.message : String((cause as { message?: string }).message ?? cause)); }
    finally { setBusy(false); }
  }
  return <div className="admin-pair-editor">
    <button type="button" className="admin-button" disabled={busy} aria-expanded={open} onClick={() => { setOpen(!open); setError(""); }}>{t(open ? "Cancel" : "Add pair")}</button>
    {open && <form className="admin-pair-editor" onSubmit={event => void submit(event)}>
      {[["name", "Pair name"], ["one", "Player one"], ["two", "Player two"]].map(([name, label]) => <label className="admin-field" key={name}><span>{t(label)}</span><input name={name} required maxLength={100} disabled={busy} /></label>)}
      {!knockout && <label className="admin-field"><span>{t("Group")}</span><select name="group" required disabled={busy} defaultValue=""><option value="" disabled>{t("Select group")}</option>{groups.map(group => <option key={group.id} value={group.id}>{group.code}</option>)}</select></label>}
      <button className="admin-button is-primary" type="submit" disabled={busy}>{t(busy ? "Saving…" : "Add pair")}</button>
      {error && <p role="alert">{t(error)}</p>}
    </form>}
  </div>;
}
