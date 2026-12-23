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
  async liste(max) { return (await this.rpc('bib_liste', { p_max: max })).map(({ par, ...f }) => ({ ...f, by: par })); }
  poser(id, f) { return this.rpc('bib_poser', { p_id: id, p_at: f.at, p_ml: f.ml, p_par: f.by, p_note: f.note }); }
  retirer(id) { return this.rpc('bib_retirer', { p_id: id }); }
}
