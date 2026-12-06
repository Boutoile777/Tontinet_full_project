// Calculs du tableau de bord (sans React : testés avec vitest).
import type { Cotisation, Membre, Tontine } from './types'

/** Une cotisation par (tour, membre), comme le serveur : celle au plus petit identifiant. */
export function comptees(cotisations: Cotisation[]): Cotisation[] {
  const gardees = new Map<string, Cotisation>()
  for (const c of [...cotisations].sort((a, b) => (a.id < b.id ? -1 : a.id > b.id ? 1 : 0))) {
    const cle = `${c.tour}/${c.membre}`
    if (!gardees.has(cle)) gardees.set(cle, c)
  }
  return [...gardees.values()]
}

export function nomMembre(m: Pick<Membre, 'prenom' | 'nom' | 'membre'> | undefined, id = ''): string {
  if (!m) return id
  return `${m.prenom ?? ''} ${m.nom ?? ''}`.trim() || m.membre
}

/** Encaissé par collecteur, du plus grand au plus petit. */
export function parCollecteur(cotisations: Cotisation[]): { collecteur: string; total: number; nombre: number }[] {
  const t = new Map<string, { total: number; nombre: number }>()
  for (const c of comptees(cotisations)) {
    const k = c.collecteur || '?'
    const v = t.get(k) ?? { total: 0, nombre: 0 }
    t.set(k, { total: v.total + c.montant, nombre: v.nombre + 1 })
  }
  return [...t.entries()].map(([collecteur, v]) => ({ collecteur, ...v })).sort((a, b) => b.total - a.total)
}

const jourIso = (d: Date) =>
  `${d.getFullYear()}-${String(d.getMonth() + 1).padStart(2, '0')}-${String(d.getDate()).padStart(2, '0')}`

/** Cotisations saisies par jour (heure du téléphone) sur les `n` derniers jours. */
export function activite(cotisations: Cotisation[], n = 14, aujourdHui = new Date()) {
  const jours: { jour: string; libelle: string; nombre: number; montant: number }[] = []
  for (let i = n - 1; i >= 0; i--) {
    const d = new Date(aujourdHui.getFullYear(), aujourdHui.getMonth(), aujourdHui.getDate() - i)
    jours.push({
      jour: jourIso(d),
      libelle: d.toLocaleDateString('fr-FR', { day: '2-digit', month: '2-digit' }),
      nombre: 0,
      montant: 0,
    })
  }
  const index = new Map(jours.map((j, i) => [j.jour, i]))
  for (const c of cotisations) {
    const i = index.get((c.cree_le ?? '').slice(0, 10))
    if (i !== undefined) {
      jours[i].nombre += 1
      jours[i].montant += c.montant
    }
  }
  return jours
}

/** Solde de chaque tour, à partir des cotisations comptées. */
export function soldesParTour(t: Tontine, cotisations: Cotisation[]): Record<number, number> {
  const s: Record<number, number> = {}
  for (const tour of t.tours) s[tour.numero] = 0
  for (const c of comptees(cotisations)) s[c.tour] = (s[c.tour] ?? 0) + c.montant
  return s
}

export function francs(n: number): string {
  return `${new Intl.NumberFormat('fr-FR').format(n)} F`
}

export function pourcent(a: number, b: number): number {
  return b <= 0 ? 0 : Math.round((100 * a) / b)
}

/** Fréquences acceptées par le serveur (machine.py), avec leur libellé. */
export const FREQUENCES: { code: string; libelle: string; rythme: string }[] = [
  { code: 'QUOTIDIENNE', libelle: 'Quotidienne', rythme: 'chaque jour' },
  { code: 'HEBDOMADAIRE', libelle: 'Hebdomadaire', rythme: 'chaque semaine' },
  { code: 'QUINZAINE', libelle: 'Toutes les deux semaines', rythme: 'toutes les deux semaines' },
  { code: 'MENSUELLE', libelle: 'Mensuelle', rythme: 'chaque mois' },
  { code: 'BIMESTRIELLE', libelle: 'Bimestrielle', rythme: 'tous les deux mois' },
  { code: 'TRIMESTRIELLE', libelle: 'Trimestrielle', rythme: 'tous les trois mois' },
  { code: 'SEMESTRIELLE', libelle: 'Semestrielle', rythme: 'tous les six mois' },
  { code: 'ANNUELLE', libelle: 'Annuelle', rythme: 'chaque année' },
]
export const rythme = (code: string) => FREQUENCES.find((f) => f.code === code)?.rythme ?? code.toLowerCase()

/** Plafond d'une cotisation, comme le serveur (MONTANT_MAX). */
export const MONTANT_MAX = 1_000_000

/** « 2 550 F » tapé de n'importe quelle façon -> 2550 (ou null). */
export function lireMontant(texte: string): number | null {
  const chiffres = texte.replace(/[^0-9]/g, '')
  if (!chiffres) return null
  const n = Number(chiffres)
  return Number.isSafeInteger(n) ? n : null
}
