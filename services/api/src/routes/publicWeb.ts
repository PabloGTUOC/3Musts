import { Router, type Request, type Response } from 'express';

export type WebLanguage = 'en' | 'es' | 'de';

export function getPublicBaseUrl(req: Request): string {
  const configured = process.env.PUBLIC_URL?.trim().replace(/\/+$/, '');
  if (configured) {
    return configured;
  }
  const host = req.get('host');
  if (host) {
    return `${req.protocol}://${host}`;
  }
  return 'http://localhost:3000';
}

export function getTestflightUrl(): string | undefined {
  const raw = process.env.TESTFLIGHT_URL?.trim();
  return raw && raw.length > 0 ? raw : undefined;
}

export function chooseLanguageFromAcceptHeader(headerValue: string | undefined): WebLanguage {
  if (!headerValue) return 'en';

  const candidates = headerValue
    .split(',')
    .map((part) => {
      const segments = part.trim().split(';');
      const tag = (segments[0] ?? '').trim().toLowerCase();
      let q = 1.0;
      for (const seg of segments.slice(1)) {
        const trimmed = seg.trim().toLowerCase();
        if (trimmed.startsWith('q=')) {
          const parsed = Number(trimmed.slice(2));
          if (!Number.isNaN(parsed)) {
            q = parsed;
          }
        }
      }
      return { tag, q };
    })
    .filter((entry) => entry.tag.length > 0 && entry.q > 0)
    .sort((a, b) => b.q - a.q);

  for (const item of candidates) {
    if (item.tag === 'es' || item.tag.startsWith('es-')) return 'es';
    if (item.tag === 'de' || item.tag.startsWith('de-')) return 'de';
    if (item.tag === 'en' || item.tag.startsWith('en-')) return 'en';
  }
  return 'en';
}

function escapeHtml(value: string): string {
  return value
    .replace(/&/g, '&amp;')
    .replace(/</g, '&lt;')
    .replace(/>/g, '&gt;')
    .replace(/"/g, '&quot;')
    .replace(/'/g, '&#39;');
}

const THREE_CIRCLES_SVG = `<svg width="68" height="68" viewBox="0 0 68 68" fill="none" xmlns="http://www.w3.org/2000/svg" aria-hidden="true">
  <circle cx="34" cy="21" r="17" fill="#E0714F" fill-opacity="0.88"/>
  <circle cx="22.5" cy="43" r="17" fill="#5B5BD6" fill-opacity="0.88"/>
  <circle cx="45.5" cy="43" r="17" fill="#2FA36B" fill-opacity="0.88"/>
</svg>`;

function renderPageShell(options: {
  lang: WebLanguage;
  title: string;
  bodyHtml: string;
  footerHtml: string;
}): string {
  return `<!doctype html>
<html lang="${options.lang}">
<head>
  <meta charset="utf-8" />
  <meta name="viewport" content="width=device-width, initial-scale=1" />
  <title>${escapeHtml(options.title)}</title>
  <style>
    :root {
      --bg: #F7F4EF;
      --surface: #FFFFFF;
      --surface-subtle: #F2EEE7;
      --text: #171614;
      --text-secondary: #6B6760;
      --border: rgba(23, 22, 20, 0.06);
      --shadow: 0 10px 28px rgba(0, 0, 0, 0.06);
      --stretch: #E0714F;
      --meditate: #5B5BD6;
      --move: #2FA36B;
      --btn-bg: #171614;
      --btn-fg: #F7F4EF;
    }
    @media (prefers-color-scheme: dark) {
      :root {
        --bg: #0E0F12;
        --surface: #1A1C21;
        --surface-subtle: #23262D;
        --text: #F5F3EE;
        --text-secondary: #A09B93;
        --border: rgba(255, 255, 255, 0.07);
        --shadow: none;
        --stretch: #F08A6A;
        --meditate: #8B8BFF;
        --move: #45C98A;
        --btn-bg: #F5F3EE;
        --btn-fg: #0E0F12;
      }
    }
    * { box-sizing: border-box; }
    body {
      margin: 0;
      min-height: 100vh;
      background: var(--bg);
      color: var(--text);
      font-family: ui-rounded, "SF Pro Rounded", -apple-system, BlinkMacSystemFont, "Segoe UI", Roboto, sans-serif;
      -webkit-font-smoothing: antialiased;
      display: flex;
      flex-direction: column;
      align-items: center;
      justify-content: center;
      padding: 28px 18px 36px;
      line-height: 1.5;
    }
    main {
      width: 100%;
      max-width: 520px;
    }
    .brand {
      display: flex;
      flex-direction: column;
      align-items: center;
      text-align: center;
      margin-bottom: 22px;
      gap: 10px;
    }
    .wordmark {
      font-size: 28px;
      font-weight: 800;
      letter-spacing: -0.02em;
      margin: 0;
    }
    .card {
      background: var(--surface);
      border: 1px solid var(--border);
      border-radius: 28px;
      padding: 26px 24px;
      box-shadow: var(--shadow);
    }
    h1 {
      font-size: 26px;
      font-weight: 700;
      line-height: 1.2;
      margin: 0 0 8px;
      letter-spacing: -0.015em;
    }
    h2 {
      font-size: 18px;
      font-weight: 700;
      margin: 22px 0 6px;
    }
    .lead {
      color: var(--text-secondary);
      margin: 0 0 22px;
      font-size: 16px;
    }
    .steps {
      display: flex;
      flex-direction: column;
      gap: 16px;
    }
    .step {
      background: var(--surface-subtle);
      border-radius: 20px;
      padding: 16px;
    }
    .step-header {
      display: flex;
      align-items: center;
      gap: 10px;
      margin-bottom: 12px;
      font-weight: 600;
      font-size: 16px;
    }
    .badge {
      width: 26px;
      height: 26px;
      border-radius: 999px;
      display: inline-flex;
      align-items: center;
      justify-content: center;
      font-size: 13px;
      font-weight: 700;
      color: #FFFFFF;
      flex-shrink: 0;
    }
    .badge-1 { background: var(--meditate); }
    .badge-2 { background: var(--move); }
    .btn {
      display: inline-flex;
      align-items: center;
      justify-content: center;
      width: 100%;
      min-height: 48px;
      padding: 12px 18px;
      border-radius: 999px;
      border: 0;
      font-family: inherit;
      font-size: 16px;
      font-weight: 700;
      text-decoration: none;
      cursor: pointer;
    }
    .btn-primary {
      background: var(--btn-bg);
      color: var(--btn-fg);
    }
    .btn-move {
      background: var(--move);
      color: #FFFFFF;
    }
    .btn-indigo {
      background: var(--meditate);
      color: #FFFFFF;
    }
    .fallback {
      margin-top: 20px;
      padding-top: 18px;
      border-top: 1px solid var(--border);
      font-size: 14px;
      color: var(--text-secondary);
    }
    .code-row {
      margin-top: 10px;
      display: flex;
      gap: 8px;
      align-items: center;
      background: var(--surface-subtle);
      border-radius: 14px;
      padding: 10px 12px;
    }
    .code-text {
      flex: 1;
      font-family: ui-monospace, SFMono-Regular, Menlo, monospace;
      font-size: 12.5px;
      color: var(--text);
      word-break: break-all;
      user-select: all;
    }
    .copy-btn {
      background: var(--surface);
      color: var(--text);
      border: 1px solid var(--border);
      border-radius: 999px;
      padding: 6px 12px;
      font-family: inherit;
      font-size: 13px;
      font-weight: 600;
      cursor: pointer;
      flex-shrink: 0;
    }
    .policy-list {
      margin: 6px 0 0;
      padding-left: 20px;
      color: var(--text-secondary);
    }
    .policy-list li {
      margin: 6px 0;
    }
    p.body {
      color: var(--text-secondary);
      margin: 0 0 10px;
    }
    a.link {
      color: var(--meditate);
      text-decoration: none;
      font-weight: 600;
    }
    a.link:hover {
      text-decoration: underline;
    }
    footer {
      margin-top: 20px;
      text-align: center;
      font-size: 13px;
      color: var(--text-secondary);
    }
  </style>
</head>
<body>
  <main>
    <div class="brand">
      ${THREE_CIRCLES_SVG}
      <p class="wordmark">3Musts</p>
    </div>
    ${options.bodyHtml}
    <footer>${options.footerHtml}</footer>
  </main>
</body>
</html>`;
}

const INVITE_COPY: Record<
  WebLanguage,
  {
    pageTitle: string;
    heading: string;
    tagline: string;
    step1Title: string;
    step1Button: string;
    step2Title: string;
    step2Button: string;
    openOnlyTitle: string;
    fallbackText: string;
    copy: string;
    copied: string;
    privacyLink: string;
  }
> = {
  en: {
    pageTitle: "You're invited to 3Musts",
    heading: "You're invited to 3Musts",
    tagline: 'Stretch. Meditate. Move. Every day.',
    step1Title: 'Install TestFlight and join the beta',
    step1Button: 'Install TestFlight & Join Beta',
    step2Title: 'Open your invite',
    step2Button: 'Open 3Musts Invite',
    openOnlyTitle: 'Open your invite in 3Musts',
    fallbackText: 'Or open 3Musts → I have an invite and paste this link.',
    copy: 'Copy',
    copied: 'Copied',
    privacyLink: 'Privacy Policy',
  },
  es: {
    pageTitle: 'Te han invitado a 3Musts',
    heading: 'Te han invitado a 3Musts',
    tagline: 'Estirar. Meditar. Moverse. Cada día.',
    step1Title: 'Instala TestFlight y únete a la beta',
    step1Button: 'Instalar TestFlight y unirse',
    step2Title: 'Abre tu invitación',
    step2Button: 'Abrir invitación en 3Musts',
    openOnlyTitle: 'Abre tu invitación en 3Musts',
    fallbackText: 'O abre 3Musts → Tengo una invitación y pega este enlace.',
    copy: 'Copiar',
    copied: 'Copiado',
    privacyLink: 'Política de privacidad',
  },
  de: {
    pageTitle: 'Du bist zu 3Musts eingeladen',
    heading: 'Du bist zu 3Musts eingeladen',
    tagline: 'Dehnen. Meditieren. Bewegen. Jeden Tag.',
    step1Title: 'Installiere TestFlight und tritt der Beta bei',
    step1Button: 'TestFlight installieren & beitreten',
    step2Title: 'Öffne deine Einladung',
    step2Button: '3Musts-Einladung öffnen',
    openOnlyTitle: 'Öffne deine Einladung in 3Musts',
    fallbackText: 'Oder öffne 3Musts → Ich habe eine Einladung und füge diesen Link ein.',
    copy: 'Kopieren',
    copied: 'Kopiert',
    privacyLink: 'Datenschutz',
  },
};

const PRIVACY_COPY: Record<
  WebLanguage,
  {
    pageTitle: string;
    heading: string;
    lead: string;
    storedTitle: string;
    storedItems: string[];
    whereTitle: string;
    whereBody: string;
    trackingTitle: string;
    trackingBody: string;
    healthTitle: string;
    healthBody: string;
    deleteTitle: string;
    deleteBody: string;
    creditsTitle: string;
    creditsBody: string;
    backNote: string;
  }
> = {
  en: {
    pageTitle: '3Musts — Privacy Policy',
    heading: 'Privacy Policy',
    lead: '3Musts is a private daily habit tracker for invited family members and friends.',
    storedTitle: 'What is stored',
    storedItems: [
      'Your email address and display name.',
      'Your logged daily activity (stretch sessions, meditation sessions, rep entries, and daily exercise plans).',
      'Your app preferences and settings (such as work hours, nudge interval, language, timezone, and breath-hold preference).',
      'The device names of your active sessions (so you can see and revoke individual devices).',
    ],
    whereTitle: 'Where your data lives',
    whereBody:
      "All account and activity data is stored on the app owner's private home server in the European Union. It is not hosted on third-party analytics or ad platforms.",
    trackingTitle: 'No tracking, no ads, no third parties',
    trackingBody:
      '3Musts contains no advertising, no behavioural tracking, no third-party analytics SDKs, and does not sell or share your data with third parties.',
    healthTitle: 'Apple Health stays on your device',
    healthBody:
      'If you enable the optional Apple Health toggle, 3Musts writes completed meditation sessions as mindful minutes and stretch sessions as flexibility workouts locally on your device. Apple Health data never leaves your device and is never uploaded to the server.',
    deleteTitle: 'Export and deletion',
    deleteBody:
      'You can export all of your own data at any time via the API export endpoint, and you can request full deletion of your account and data at any time by contacting the server admin who invited you.',
    creditsTitle: 'Exercise data',
    creditsBody:
      'Exercise illustrations and descriptions come from RepDB (repdb.co) and free-exercise-db, and are served exclusively to signed-in users.',
    backNote: '3Musts · Private family & friends instance',
  },
  es: {
    pageTitle: '3Musts — Política de privacidad',
    heading: 'Política de privacidad',
    lead: '3Musts es un registro privado de hábitos diarios para familiares y amigos invitados.',
    storedTitle: 'Qué datos se guardan',
    storedItems: [
      'Tu correo electrónico y tu nombre.',
      'Tu actividad diaria registrada (sesiones de estiramiento, meditación, repeticiones y planes diarios).',
      'Tus preferencias y ajustes (horario laboral, intervalo de avisos, idioma, zona horaria y pausas de respiración).',
      'Los nombres de los dispositivos con sesión iniciada (para que puedas revisarlos o revocarlos).',
    ],
    whereTitle: 'Dónde se guardan',
    whereBody:
      'Todos los datos de tu cuenta y tu actividad se almacenan en el servidor doméstico privado del propietario, ubicado en la Unión Europea.',
    trackingTitle: 'Sin rastreo, sin anuncios y sin terceros',
    trackingBody:
      '3Musts no incluye publicidad, ni seguimiento de comportamiento, ni SDKs de analítica de terceros, y nunca vende ni comparte tus datos.',
    healthTitle: 'Apple Health nunca sale de tu dispositivo',
    healthBody:
      'Si activas la opción de Apple Health, 3Musts guarda las meditaciones como minutos de atención plena y los estiramientos como entrenamientos de flexibilidad en tu propio dispositivo. Los datos de Apple Health nunca se envían al servidor.',
    deleteTitle: 'Exportación y eliminación',
    deleteBody:
      'Puedes exportar tus datos en cualquier momento y solicitar la eliminación completa de tu cuenta y actividad contactando con la persona administradora que te invitó.',
    creditsTitle: 'Datos de ejercicios',
    creditsBody:
      'Las ilustraciones y descripciones de ejercicios proceden de RepDB (repdb.co) y free-exercise-db, y se sirven únicamente a usuarios con sesión iniciada.',
    backNote: '3Musts · Instancia privada para familia y amigos',
  },
  de: {
    pageTitle: '3Musts — Datenschutz',
    heading: 'Datenschutz',
    lead: '3Musts ist ein privater Gewohnheits-Tracker für eingeladene Familienmitglieder und Freunde.',
    storedTitle: 'Welche Daten gespeichert werden',
    storedItems: [
      'Deine E-Mail-Adresse und dein Anzeigename.',
      'Deine protokollierten Aktivitäten (Dehneinheiten, Meditationssitzungen, Wiederholungen und Tagespläne).',
      'Deine Einstellungen (Arbeitszeiten, Erinnerungsintervall, Sprache, Zeitzone und Atempausen).',
      'Die Gerätenamen deiner aktiven Sitzungen (damit du einzelne Geräte einsehen und widerrufen kannst).',
    ],
    whereTitle: 'Wo deine Daten liegen',
    whereBody:
      'Alle Konto- und Aktivitätsdaten werden ausschließlich auf dem privaten Heimserver des Betreibers in der Europäischen Union gespeichert.',
    trackingTitle: 'Kein Tracking, keine Werbung, keine Dritten',
    trackingBody:
      '3Musts enthält keine Werbung, kein Nutzer-Tracking, keine Analyse-SDKs von Drittanbietern und gibt deine Daten niemals an Dritte weiter.',
    healthTitle: 'Apple Health bleibt auf deinem Gerät',
    healthBody:
      'Wenn du optional Apple Health aktivierst, schreibt 3Musts abgeschlossene Meditationen als Achtsamkeitsminuten und Dehneinheiten als Flexibilitätstrainings lokal auf dein Gerät. Apple-Health-Daten verlassen dein Gerät niemals und werden nicht an den Server übertragen.',
    deleteTitle: 'Export und Löschung',
    deleteBody:
      'Du kannst deine eigenen Daten jederzeit exportieren und die vollständige Löschung deines Kontos sowie aller Daten jederzeit bei der einladenden Administrator-Person anfordern.',
    creditsTitle: 'Übungsdaten',
    creditsBody:
      'Übungsillustrationen und -beschreibungen stammen von RepDB (repdb.co) und free-exercise-db und werden ausschließlich angemeldeten Nutzern bereitgestellt.',
    backNote: '3Musts · Private Instanz für Familie & Freunde',
  },
};

export function createPublicWebRouter(): Router {
  const router = Router();

  router.get('/.well-known/apple-app-site-association', (_req: Request, res: Response) => {
    res.type('application/json').status(200).json({
      applinks: {
        details: [
          {
            appIDs: ['63CZCUTA77.es.opinasdeque.threemusts'],
            components: [
              {
                '/': '/invite/*',
                comment: 'Matches universal invite links',
              },
            ],
          },
        ],
      },
    });
  });

  router.get('/invite/:code', (req: Request, res: Response) => {
    const lang = chooseLanguageFromAcceptHeader(req.get('accept-language'));
    const copy = INVITE_COPY[lang];
    const code = String(req.params.code ?? '');
    const publicBaseUrl = getPublicBaseUrl(req);
    const inviteUrl = `${publicBaseUrl}/invite/${encodeURIComponent(code)}`;
    const testflightUrl = getTestflightUrl();

    const safeInviteUrl = escapeHtml(inviteUrl);
    const safeCopied = escapeHtml(copy.copied);

    const step1Html = testflightUrl
      ? `<div class="step">
          <div class="step-header">
            <span class="badge badge-1">1</span>
            <span>${escapeHtml(copy.step1Title)}</span>
          </div>
          <a class="btn btn-indigo" href="${escapeHtml(testflightUrl)}">${escapeHtml(copy.step1Button)}</a>
        </div>`
      : '';

    const step2Html = testflightUrl
      ? `<div class="step">
          <div class="step-header">
            <span class="badge badge-2">2</span>
            <span>${escapeHtml(copy.step2Title)}</span>
          </div>
          <a class="btn btn-move" href="${safeInviteUrl}">${escapeHtml(copy.step2Button)}</a>
        </div>`
      : `<div class="step">
          <div class="step-header">
            <span>${escapeHtml(copy.openOnlyTitle)}</span>
          </div>
          <a class="btn btn-move" href="${safeInviteUrl}">${escapeHtml(copy.step2Button)}</a>
        </div>`;

    const bodyHtml = `<section class="card">
      <h1>${escapeHtml(copy.heading)}</h1>
      <p class="lead">${escapeHtml(copy.tagline)}</p>
      <div class="steps">
        ${step1Html}
        ${step2Html}
      </div>
      <div class="fallback">
        <div>${escapeHtml(copy.fallbackText)}</div>
        <div class="code-row">
          <span class="code-text" id="invite-link">${safeInviteUrl}</span>
          <button type="button" class="copy-btn" onclick="navigator.clipboard?.writeText(document.getElementById('invite-link').textContent).then(()=>{this.textContent='${safeCopied}'})">${escapeHtml(copy.copy)}</button>
        </div>
      </div>
    </section>`;

    const footerHtml = `<a class="link" href="/privacy">${escapeHtml(copy.privacyLink)}</a>`;

    res
      .type('text/html; charset=utf-8')
      .status(200)
      .send(
        renderPageShell({
          lang,
          title: copy.pageTitle,
          bodyHtml,
          footerHtml,
        })
      );
  });

  router.get('/privacy', (req: Request, res: Response) => {
    const lang = chooseLanguageFromAcceptHeader(req.get('accept-language'));
    const copy = PRIVACY_COPY[lang];

    const listItemsHtml = copy.storedItems
      .map((item) => `<li>${escapeHtml(item)}</li>`)
      .join('');

    const bodyHtml = `<section class="card">
      <h1>${escapeHtml(copy.heading)}</h1>
      <p class="lead">${escapeHtml(copy.lead)}</p>

      <h2>${escapeHtml(copy.storedTitle)}</h2>
      <ul class="policy-list">${listItemsHtml}</ul>

      <h2>${escapeHtml(copy.whereTitle)}</h2>
      <p class="body">${escapeHtml(copy.whereBody)}</p>

      <h2>${escapeHtml(copy.trackingTitle)}</h2>
      <p class="body">${escapeHtml(copy.trackingBody)}</p>

      <h2>${escapeHtml(copy.healthTitle)}</h2>
      <p class="body">${escapeHtml(copy.healthBody)}</p>

      <h2>${escapeHtml(copy.deleteTitle)}</h2>
      <p class="body">${escapeHtml(copy.deleteBody)}</p>

      <h2>${escapeHtml(copy.creditsTitle)}</h2>
      <p class="body">${escapeHtml(copy.creditsBody)}</p>
    </section>`;

    res
      .type('text/html; charset=utf-8')
      .status(200)
      .send(
        renderPageShell({
          lang,
          title: copy.pageTitle,
          bodyHtml,
          footerHtml: escapeHtml(copy.backNote),
        })
      );
  });

  return router;
}
