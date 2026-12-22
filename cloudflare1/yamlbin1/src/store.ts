import { DurableObject } from 'cloudflare:workers';

type Metadata = { id: string; name: string; createdAt: string; updatedAt: string; version: number };

// One private workspace per deployment. No awaits between a version check and its write.
export class BinStore extends DurableObject<unknown> {
  private sql = this.ctx.storage.sql;

  constructor(ctx: DurableObjectState, env: unknown) {
    super(ctx, env);
    this.sql.exec(`CREATE TABLE IF NOT EXISTS bins (
      id TEXT PRIMARY KEY, name TEXT NOT NULL, yaml TEXT NOT NULL,
      createdAt TEXT NOT NULL, updatedAt TEXT NOT NULL, version INTEGER NOT NULL, scope TEXT
    )`);
  }

  list(scope: string | null) {
    return this.sql.exec<Metadata>(`SELECT id, name, createdAt, updatedAt, version
      FROM bins WHERE ? IS NULL OR scope = ? ORDER BY updatedAt DESC, rowid DESC`, scope, scope).toArray();
  }

  overview() {
    return this.sql.exec<Metadata & { scope: string | null; bytes: number }>(`
      SELECT id, name, createdAt, updatedAt, version, scope, length(CAST(yaml AS BLOB)) AS bytes
      FROM bins ORDER BY updatedAt DESC, rowid DESC`).toArray();
  }

  read(id: string, scope: string | null) {
    return this.sql.exec<Metadata & { yaml: string }>(`SELECT id, name, createdAt, updatedAt, version, yaml
      FROM bins WHERE id = ? AND (? IS NULL OR scope = ?)`, id, scope, scope).toArray()[0];
  }

  create(name: string, yaml: string, scope: string | null) {
    const now = new Date().toISOString();
    return this.sql.exec<Metadata>(`INSERT INTO bins VALUES (?, ?, ?, ?, ?, 1, ?)
      RETURNING id, name, createdAt, updatedAt, version`, crypto.randomUUID(), name, yaml, now, now, scope).one();
  }

  change(id: string, scope: string | null, ifMatch: string | null, update?: { name: string | null; yaml: string }) {
    const current = this.read(id, scope);
    if (!current) return { status: 404 } as const;
    // Cloudflare may weaken ETags when compressing a response for a browser.
    // We compare the document version, independent of transport encoding.
    const tag = ifMatch?.replace(/^W\//, '');
    if (tag !== undefined && tag !== '*' && tag !== `"${current.version}"`) {
      return { status: 412 } as const;
    }
    if (!update) {
      this.sql.exec('DELETE FROM bins WHERE id = ?', id);
      return { status: 204 } as const;
    }
    const metadata = this.sql.exec<Metadata>(`UPDATE bins SET name = ?, yaml = ?,
      updatedAt = ?, version = version + 1 WHERE id = ?
      RETURNING id, name, createdAt, updatedAt, version`,
      update.name ?? current.name, update.yaml, new Date().toISOString(), id).one();
    return { status: 200, metadata } as const;
  }
}
