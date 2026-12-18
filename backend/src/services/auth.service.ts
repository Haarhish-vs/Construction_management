import { createHmac, randomBytes, randomUUID } from "node:crypto";

import bcrypt from "bcrypt";
import { errors, jwtVerify, SignJWT } from "jose";

import { AppError } from "../errors/app-error.js";
import type { AdminRecord, AuthStore } from "../repositories/auth.repository.js";

export interface AuthSettings {
  secret: string;
  /** Such as "12h". */
  expiresIn: string;
  saltRounds: number;
}

/** What the rest of the server may know about the signed-in admin. Never the password hash. */
export interface Session {
  admin: { id: string; email: string; lastLoginAt: string | null };
  tokenId: string;
  /** Epoch seconds. */
  expiresAt: number;
}

const ISSUER = "rd-construction";
const AUDIENCE = "rd-construction-admin";

const wrongCredentials = () => new AppError(401, "INVALID_CREDENTIALS", "Email or password is incorrect");
const notSignedIn = () => new AppError(401, "UNAUTHORIZED", "Please sign in");

export class AuthService {
  private readonly key: Uint8Array;
  // Compared against when the email is unknown, so both cases take the same time.
  private readonly decoy: Promise<string>;

  constructor(
    private readonly store: AuthStore,
    private readonly settings: AuthSettings,
  ) {
    this.key = new TextEncoder().encode(settings.secret);
    this.decoy = bcrypt.hash(randomBytes(32).toString("hex"), settings.saltRounds);
  }

  async login(email: string, password: string) {
    const admin = await this.store.findByEmail(email);
    const matches = await bcrypt.compare(password, admin?.password_hash ?? (await this.decoy));
    // One answer for every reason, so the response does not reveal which part was wrong.
    if (!admin || !matches || !admin.is_active) throw wrongCredentials();

    const token = await new SignJWT({ pv: this.passwordVersion(admin) })
      .setProtectedHeader({ alg: "HS256" })
      .setSubject(admin.id)
      .setJti(randomUUID())
      .setIssuer(ISSUER)
      .setAudience(AUDIENCE)
      .setIssuedAt()
      .setExpirationTime(this.settings.expiresIn)
      .sign(this.key);
    await this.store.recordLogin(admin.id);
    const { expiresAt } = await this.authenticate(token);
    return {
      token,
      tokenType: "Bearer",
      expiresAt: new Date(expiresAt * 1000).toISOString(),
      admin: { id: admin.id, email: admin.email },
    };
  }

  /** Checks the signature and expiry, then that the admin still exists and the token was not signed out. */
  async authenticate(token: string): Promise<Session> {
    const { sub, jti, exp, pv } = await this.verify(token);
    const admin = await this.store.findById(sub as string);
    // A changed password or a disabled account ends every session.
    if (!admin?.is_active || pv !== this.passwordVersion(admin)) throw notSignedIn();
    if (await this.store.isRevoked(jti as string)) throw notSignedIn();
    return {
      admin: { id: admin.id, email: admin.email, lastLoginAt: admin.last_login_at?.toISOString() ?? null },
      tokenId: jti as string,
      expiresAt: exp as number,
    };
  }

  async logout(session: Session): Promise<void> {
    await this.store.revoke(session.tokenId, session.expiresAt);
  }

  private async verify(token: string) {
    try {
      const { payload } = await jwtVerify(token, this.key, {
        algorithms: ["HS256"],
        issuer: ISSUER,
        audience: AUDIENCE,
        requiredClaims: ["sub", "jti", "exp"],
      });
      return payload;
    } catch (error) {
      if (error instanceof errors.JWTExpired) {
        throw new AppError(401, "TOKEN_EXPIRED", "Your session has expired. Please sign in again");
      }
      throw notSignedIn();
    }
  }

  private passwordVersion(admin: AdminRecord) {
    return createHmac("sha256", this.key).update(admin.password_hash).digest("base64url").slice(0, 16);
  }
}
