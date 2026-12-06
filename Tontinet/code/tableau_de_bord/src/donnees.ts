// Chargement des données du tableau : toutes les tontines (fiche, cotisations,
// tour en cours, conflits, signalements), les collecteurs et l'état des 3
// répliques. Rechargé toutes les 20 s, et tout de suite quand un événement
// arrive par le flux temps réel.
import { useCallback, useEffect, useRef, useState } from 'react'
import { appel, lire } from './api'
import type {
  Collecteur, Cotisation, DetailTour, EtatReplique, FicheEnConflit, ResumeTontine, Signalement, Tontine, VueTontine,
} from './types'

export const REPLIQUES = ['r1', 'r2', 'r3'] as const

export interface Donnees {
  tontines: VueTontine[]
  collecteurs: Collecteur[]
  grappe: Record<string, EtatReplique | null>
  majLe: Date | null
  erreur: string | null
  charge: boolean
}

async function etatReplique(r: string): Promise<EtatReplique | null> {
  try {
    const rep = await fetch(`/repliques/${r}/etat`, { signal: AbortSignal.timeout(2500) })
    return rep.ok ? ((await rep.json()) as EtatReplique) : null
  } catch {
    return null
  }
}

async function vueTontine(id: string): Promise<VueTontine> {
  const [tontine, cotisations, conflits, signalements] = await Promise.all([
    appel<Tontine>('GET', `/tontines/${id}`),
    lire<Cotisation[]>(`/tontines/${id}/cotisations`, []),
    lire<{ membres: FicheEnConflit[] }>(`/tontines/${id}/conflits`, { membres: [] }),
    lire<{ signalements: Signalement[] }>(`/tontines/${id}/signalements`, { signalements: [] }),
  ])
  const tours: Record<number, DetailTour> = {}
  if (tontine.tour_courant) {
    const d = await lire<DetailTour | null>(`/tontines/${id}/tours/${tontine.tour_courant}`, null)
    if (d) tours[tontine.tour_courant] = d
  }
  return { tontine, cotisations, tours, conflits: conflits.membres, signalements: signalements.signalements }
}

export function useDonnees() {
  const [d, setD] = useState<Donnees>({ tontines: [], collecteurs: [], grappe: {}, majLe: null, erreur: null, charge: true })
  const enCours = useRef<Promise<void> | null>(null)
  const encore = useRef(false)

  const charger = useCallback(async (): Promise<void> => {
    // Un seul chargement à la fois ; une demande pendant un chargement en relance un après.
    if (enCours.current) {
      encore.current = true
      return enCours.current
    }
    const tache = (async () => {
      const grappe = Object.fromEntries(await Promise.all(REPLIQUES.map(async (r) => [r, await etatReplique(r)])))
      try {
        const [liste, collecteurs] = await Promise.all([
          appel<ResumeTontine[]>('GET', '/tontines'),
          lire<Collecteur[]>('/collecteurs', []),
        ])
        const tontines = await Promise.all(liste.map((t) => vueTontine(t.id)))
        setD({ tontines, collecteurs, grappe, majLe: new Date(), erreur: null, charge: false })
      } catch (e) {
        setD((avant) => ({ ...avant, grappe, erreur: (e as Error).message, charge: false }))
      }
    })()
    enCours.current = tache
    await tache
    enCours.current = null
    if (encore.current) {
      encore.current = false
      await charger()
    }
  }, [])

  useEffect(() => {
    void charger()
    const minuteur = setInterval(() => void charger(), 20_000)
    return () => clearInterval(minuteur)
  }, [charger])

  return { ...d, recharger: charger }
}
