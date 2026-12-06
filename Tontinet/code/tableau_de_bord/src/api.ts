// Appels à l'API, par Nginx (même adresse que la page : pas de CORS).
// Le jeton (8 h) est gardé pour l'onglet seulement (sessionStorage).

const CLE = 'tontinet-jeton'

export class ErreurApi extends Error {
  constructor(public code: number, message: string) {
    super(message)
  }
}

let surExpiration: () => void = () => {}
export const quandSessionExpire = (f: () => void) => { surExpiration = f }

export const jeton = () => sessionStorage.getItem(CLE)
export const deconnecter = () => sessionStorage.removeItem(CLE)

export async function connecter(motDePasse: string): Promise<void> {
  const r = await fetch('/organisatrice/connexion', {
    method: 'POST',
    headers: { 'Content-Type': 'application/json' },
    body: JSON.stringify({ mot_de_passe: motDePasse }),
  })
  if (!r.ok) throw new ErreurApi(r.status, await message(r))
  sessionStorage.setItem(CLE, (await r.json()).acces)
}

async function message(r: Response): Promise<string> {
  if (r.status === 429) return 'Trop d’essais. Réessayez dans quelques minutes.'
  if (r.status === 401) return 'Mot de passe incorrect.'
  if (r.status >= 502) return 'Service injoignable pour le moment.'
  try {
    const d = (await r.json()).detail
    return typeof d === 'string' ? d : JSON.stringify(d)
  } catch {
    return `Erreur ${r.status}`
  }
}

export async function appel<T>(methode: string, chemin: string, corps?: unknown): Promise<T> {
  let r: Response
  try {
    r = await fetch(chemin, {
      method: methode,
      headers: {
        Authorization: `Bearer ${jeton() ?? ''}`,
        ...(corps === undefined ? {} : { 'Content-Type': 'application/json' }),
      },
      body: corps === undefined ? undefined : JSON.stringify(corps),
    })
  } catch {
    throw new ErreurApi(0, 'Service injoignable : vérifiez la connexion.')
  }
  if (r.status === 401 && chemin !== '/organisatrice/connexion') {
    deconnecter()
    surExpiration()
  }
  if (!r.ok) throw new ErreurApi(r.status, await message(r))
  return r.json() as Promise<T>
}

/** Lecture tolérante : une réponse manquante ne bloque pas tout le tableau. */
export async function lire<T>(chemin: string, defaut: T): Promise<T> {
  try {
    return await appel<T>('GET', chemin)
  } catch (e) {
    if (e instanceof ErreurApi && e.code === 401) throw e
    return defaut
  }
}
