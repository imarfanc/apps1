CREATE TABLE sites (
 id TEXT PRIMARY KEY, name TEXT NOT NULL, enabled INTEGER NOT NULL DEFAULT 0,
 rev INTEGER NOT NULL DEFAULT 1, config TEXT NOT NULL
);
CREATE TABLE users (
 site TEXT NOT NULL REFERENCES sites(id), uid TEXT NOT NULL, login TEXT NOT NULL,
 method TEXT NOT NULL, secret TEXT, enabled INTEGER NOT NULL DEFAULT 1, rev INTEGER NOT NULL DEFAULT 1,
 PRIMARY KEY(site,uid), UNIQUE(site,method,login)
);
CREATE TABLE tokens (
 hash TEXT PRIMARY KEY, kind TEXT NOT NULL, site TEXT NOT NULL, uid TEXT NOT NULL,
 rev INTEGER NOT NULL, user_rev INTEGER NOT NULL, expires INTEGER NOT NULL,
 challenge TEXT NOT NULL, callback TEXT NOT NULL, state TEXT NOT NULL,
 FOREIGN KEY(site,uid) REFERENCES users(site,uid)
);
CREATE INDEX token_expiry ON tokens(expires);
CREATE TABLE records (
 site TEXT NOT NULL, uid TEXT NOT NULL, collection TEXT NOT NULL, id TEXT NOT NULL,
 data TEXT NOT NULL, version INTEGER NOT NULL DEFAULT 1, PRIMARY KEY(site,uid,collection,id),
 FOREIGN KEY(site,uid) REFERENCES users(site,uid)
);
CREATE TABLE results (
 site TEXT NOT NULL, uid TEXT NOT NULL, id TEXT NOT NULL, api TEXT NOT NULL, model TEXT NOT NULL,
 settings TEXT NOT NULL, fingerprint TEXT, created INTEGER NOT NULL, ready INTEGER NOT NULL DEFAULT 0,
 text TEXT, mime TEXT, size INTEGER, version INTEGER NOT NULL DEFAULT 1,
 PRIMARY KEY(site,uid,id), UNIQUE(site,uid,fingerprint), FOREIGN KEY(site,uid) REFERENCES users(site,uid)
);
CREATE TABLE usage (site TEXT NOT NULL, api TEXT NOT NULL, day TEXT NOT NULL, attempts INTEGER NOT NULL, units INTEGER NOT NULL, PRIMARY KEY(site,api,day));
CREATE TABLE audit (at TEXT DEFAULT CURRENT_TIMESTAMP, actor TEXT NOT NULL, site TEXT NOT NULL, action TEXT NOT NULL);
