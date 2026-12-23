import type { Request, RequestHandler } from 'express';
import { ipKeyGenerator, rateLimit } from 'express-rate-limit';

export function getClientRateLimitKey(req: Request): string {
  const cfIp = req.get('cf-connecting-ip');
  if (cfIp && cfIp.trim().length > 0) {
    return cfIp.trim();
  }
  return ipKeyGenerator(req.ip ?? '127.0.0.1');
}

export function createPerMinuteRateLimiter(maxRequests: number): RequestHandler {
  return rateLimit({
    windowMs: 60_000,
    limit: maxRequests,
    standardHeaders: 'draft-8',
    legacyHeaders: false,
    keyGenerator: getClientRateLimitKey,
    handler: (_req, res) => {
      res.status(429).json({ error: 'rate_limited', message: 'Too many requests' });
    },
  });
}
