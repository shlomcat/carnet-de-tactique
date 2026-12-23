# Carnet de biberons

Suivi partagé des biberons, sans compte : un lien d'invitation suffit.

- `index.html`, `db.js` : le site (GitHub Pages)
- `config.js` : adresse et clé publique Supabase
- `schema.sql` : la base. Les données ne sont lisibles qu'avec le code du carnet, qui n'est jamais dans ce dépôt.

Créer un carnet (dans l'éditeur SQL de Supabase, avec un long code aléatoire) :

    insert into biberons.carnets(code_hash)
    values (encode(sha256(convert_to('LE-CODE', 'UTF8')), 'hex'));
