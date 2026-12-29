// Accès au carnet partagé : appelle les fonctions Supabase, avec le code du carnet.
class Carnet {
  constructor(code) { this.code = code; }
  async rpc(name, args = {}) {
    const { url, key } = window.CARNET;
    const r = await fetch(`${url}/rest/v1/rpc/${name}`, {
      method: 'POST', cache: 'no-store', signal: AbortSignal.timeout(12000),
      headers: { apikey: key, 'Content-Type': 'application/json' },
      body: JSON.stringify({ p_code: this.code, ...args }) });
    if (r.ok) return r.status === 204 ? null : r.json();
    const e = await r.json().catch(() => ({}));
    throw Object.assign(new Error(e.message || r.status), { code: e.message === 'code_invalide' ? 'code' : 'reseau' });
  }
  etat(max) { return this.rpc('amis_etat', { p_max: max }); }
  poser(id, f) { return this.rpc('amis_poser', { p_id: id, p_at: f.at, p_ml: f.ml, p_par: f.by, p_note: f.note, p_type: f.type }); }
  retirer(id) { return this.rpc('amis_retirer', { p_id: id }); }
  soin(jour, soin, s) { return this.rpc('amis_soin', { p_jour: jour, p_soin: soin, p_at: s.at, p_par: s.by }); }
  retirerSoin(jour, soin) { return this.rpc('amis_soin_retirer', { p_jour: jour, p_soin: soin }); }
  etape(id, fait) { return this.rpc('amis_etape', { p_etape: id, p_fait: fait }); }
  bebe(b) { return this.rpc('amis_bebe', { p_prenom: b.prenom, p_ne: b.ne }); }
  repere(minutes) { return this.rpc('amis_repere', { p_minutes: minutes }); }
}
