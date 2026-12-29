-- Sign in with Apple refresh token (encrypted), so Delete account can revoke it as Apple requires.
ALTER TABLE "User" ADD COLUMN "appleRefreshToken" TEXT;
