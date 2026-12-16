// Révoque le certificat « Apple Development » que la signature automatique a créé pendant ce run.
// Chaque run démarre sur un Mac vierge : sans ça, un certificat de plus s'ajoute au compte à chaque envoi,
// jusqu'à la limite d'Apple. L'envoi TestFlight, lui, est signé par le certificat « Distribution Managed », qui reste.
// Seuls les certificats présents dans le trousseau de ce Mac sont visés (comparés par numéro de série).
// Usage : node Support/revoke-ci-certificate.mjs <AuthKey.p8>  (ASC_KEY_ID et ASC_ISSUER_ID dans l'environnement)
import { execFileSync } from 'node:child_process';
import { X509Certificate, createPrivateKey, sign } from 'node:crypto';
import { readFileSync } from 'node:fs';

const [keyPath] = process.argv.slice(2);
const { ASC_KEY_ID: keyId, ASC_ISSUER_ID: issuer } = process.env;
if (!keyPath || !keyId || !issuer) throw new Error('Clé App Store Connect manquante');

// Les numéros de série des certificats de développement du trousseau de ce Mac.
const pem = execFileSync('security', ['find-certificate', '-a', '-c', 'Apple Development', '-p'], { encoding: 'utf8' });
const serial = (s) => s.toUpperCase().replace(/[^0-9A-F]/g, '').replace(/^0+/, '');
const local = new Set((pem.match(/-----BEGIN CERTIFICATE-----[\s\S]+?-----END CERTIFICATE-----/g) ?? [])
    .map((block) => serial(new X509Certificate(block).serialNumber)));
if (!local.size) { console.log('Aucun certificat de développement sur ce Mac.'); process.exit(0); }

// Jeton de l'API App Store Connect (ES256, 10 minutes).
const b64 = (value) => Buffer.from(typeof value === 'string' ? value : JSON.stringify(value)).toString('base64url');
const now = Math.floor(Date.now() / 1000);
const unsigned = `${b64({ alg: 'ES256', kid: keyId, typ: 'JWT' })}.${b64({ iss: issuer, iat: now, exp: now + 600, aud: 'appstoreconnect-v1' })}`;
const signature = sign('sha256', Buffer.from(unsigned), { key: createPrivateKey(readFileSync(keyPath)), dsaEncoding: 'ieee-p1363' });
const headers = { Authorization: `Bearer ${unsigned}.${signature.toString('base64url')}` };

const api = 'https://api.appstoreconnect.apple.com/v1/certificates';
const list = await fetch(`${api}?filter[certificateType]=DEVELOPMENT&limit=200`, { headers });
if (!list.ok) throw new Error(`Liste des certificats : HTTP ${list.status} ${await list.text()}`);
const mine = (await list.json()).data.filter((cert) => local.has(serial(cert.attributes.serialNumber ?? '')));

for (const cert of mine) {
    const response = await fetch(`${api}/${cert.id}`, { method: 'DELETE', headers });
    if (!response.ok) throw new Error(`Révocation de ${cert.attributes.name} : HTTP ${response.status} ${await response.text()}`);
    console.log(`Révoqué : ${cert.attributes.name} (${cert.attributes.serialNumber}), expirait le ${cert.attributes.expirationDate}`);
}
if (!mine.length) console.log('Aucun certificat de ce run à révoquer.');
