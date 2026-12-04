"use client";

import { useRef, useState } from "react";
import { supabase } from "@/lib/supabase";
import { useAdminUI } from "./admin-ui";

type Props = {
  mode: "match" | "qualification";
  tournamentId: string;
  groups: { id: string; code: string; qualify_count: number }[];
  members: { group_id: string; pair_id: string }[];
  pairs: { id: string; name: string }[];
  onSaved: () => void;
};

export default function GroupEditing({ mode, tournamentId, groups, members, pairs, onSaved }: Props) {
  const { t } = useAdminUI();
  const [groupId, setGroupId] = useState(groups[0]?.id ?? "");
  const [adding, setAdding] = useState(false);
  const [one, setOne] = useState("");
  const [two, setTwo] = useState("");
  const [counts, setCounts] = useState<Record<string, number>>(Object.fromEntries(groups.map(group => [group.id, group.qualify_count])));
  const [busy, setBusy] = useState(false);
  const [message, setMessage] = useState("");
  const requestId = useRef<string | null>(null);
  const saving = useRef(false);
  const choices = pairs.filter(pair => members.some(member => member.group_id === groupId && member.pair_id === pair.id));
  const total = Object.values(counts).reduce((sum, count) => sum + count, 0);
  const invalidCounts = total < 2 || total > 64 || groups.some(group =>
    !Number.isInteger(counts[group.id]) || counts[group.id] < 0 ||
    counts[group.id] > members.filter(member => member.group_id === group.id).length);

  async function save(kind: "match" | "qualification") {
    if (saving.current) return;
    saving.current = true;
    setBusy(true);
    setMessage("");
    try {
      requestId.current ??= crypto.randomUUID();
      const result = kind === "match"
        ? await supabase.rpc("add_group_match", { p_group_id: groupId, p_pair_one_id: one, p_pair_two_id: two, p_match_id: requestId.current })
        : await supabase.rpc("set_group_qualification", { p_tournament_id: tournamentId, p_counts: counts });
      if (result.error) throw result.error;
      requestId.current = null;
      if (kind === "match") { setOne(""); setTwo(""); setAdding(false); }
      setMessage(kind === "match" ? "Match added." : "Qualification saved. Confirm the playoff draw to apply the new selection.");
      onSaved();
    } catch (error) {
      setMessage(error instanceof Error ? error.message : (error as { message?: string }).message ?? "Could not save. Try again.");
    } finally {
      saving.current = false;
      setBusy(false);
    }
  }

  return <section className="admin-group-editing">
    {mode === "match" ? <>
      <button type="button" className="admin-button" aria-expanded={adding} disabled={busy} onClick={() => setAdding(!adding)}>{t(adding ? "Cancel" : "Add match")}</button>
      {adding && <>
          <h3>{t("Additional group match")}</h3>
          <p>{t("The result of this match counts in the group standings.")}</p>
          <fieldset disabled={busy} className="admin-form-grid">
            <label className="admin-field"><span>{t("Group")}</span>
              <select value={groupId} onChange={event => { setGroupId(event.target.value); setOne(""); setTwo(""); requestId.current = null; }}>
                {groups.map(group => <option key={group.id} value={group.id}>{group.code}</option>)}
              </select>
            </label>
            {[one, two].map((value, index) => <label className="admin-field" key={index}>
              <span>{t("Pair")} {index + 1}</span>
              <select value={value} onChange={event => { (index === 0 ? setOne : setTwo)(event.target.value); requestId.current = null; }}>
                <option value="">{t("Select")}</option>
                {choices.map(pair => <option key={pair.id} value={pair.id}>{pair.name}</option>)}
              </select>
            </label>)}
            <button type="button" className="admin-button" disabled={!one || !two || one === two} onClick={() => void save("match")}>{t("Add match")}</button>
          </fieldset>
      </>}
    </> : <>
      <p>{t("Set how many pairs advance from each group. Then confirm the playoff draw.")}</p>
      <fieldset disabled={busy} className="admin-form-grid">
        {groups.map(group => <label className="admin-field" key={group.id}>
          <span>{t("Group")} {group.code}</span>
          <input type="number" min={0} max={members.filter(member => member.group_id === group.id).length} value={counts[group.id]}
            onChange={event => setCounts(current => ({ ...current, [group.id]: Number(event.target.value) }))} />
        </label>)}
        <button type="button" className="admin-button" disabled={invalidCounts} onClick={() => void save("qualification")}>{t("Save qualification")} · {total}</button>
      </fieldset>
    </>}
    {message && <p role="status">{t(message)}</p>}
  </section>;
}
