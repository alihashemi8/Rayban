import { randomBytes, scrypt as derive } from "node:crypto";
import { promisify } from "node:util";
import { writeFile, link, rename, mkdir, unlink } from "node:fs/promises";
import { resolve } from "node:path";

const scrypt = promisify(derive);

const [username, passwordArgument, ...options] = process.argv.slice(2);
const dataDir = resolve(process.env.RAYBAN_DATA_DIR || ".data");
const adminFile = resolve(dataDir, "admin.json");

if (!username || !passwordArgument || options.some((option) => option !== "--force")) {
  console.error("Usage: node scripts/create-admin.mjs <username> --password-stdin [--force]");
  process.exit(1);
}

if (!/^[a-zA-Z0-9_-]{3,50}$/.test(username)) {
  console.error("Error: Username must be 3-50 alphanumeric characters (letters, numbers, _ or -).");
  process.exit(1);
}

let password = passwordArgument;
if (passwordArgument === "--password-stdin") {
  password = "";
  process.stdin.setEncoding("utf8");
  for await (const chunk of process.stdin) {
    password += chunk;
    if (password.length > 130) break;
  }
  password = password.replace(/\r?\n$/, "");
}
if (password.length < 12 || password.length > 128 || /[\r\n]/.test(password)) {
  console.error("Error: Password must be between 12 and 128 characters long.");
  process.exit(1);
}

await mkdir(dataDir, { recursive: true, mode: 0o700 });

const salt = randomBytes(32).toString("hex");
const hash = (await scrypt(password, salt, 64)).toString("hex");
const record = { username, salt, hash };

const temporary = adminFile + "." + randomBytes(8).toString("hex") + ".tmp";
await writeFile(temporary, JSON.stringify(record, null, 2), { mode: 0o600, flag: "wx" });
try {
  if (options.includes("--force")) await rename(temporary, adminFile);
  else await link(temporary, adminFile);
  console.log(`Admin user "${username}" configured in ${adminFile}.`);
} catch (error) {
  if (error.code !== "EEXIST") throw error;
  console.error(`Admin account already exists in ${adminFile}. Pass --force to overwrite.`);
  process.exitCode = 1;
} finally {
  await unlink(temporary).catch((error) => {
    if (error.code !== "ENOENT") throw error;
  });
}
