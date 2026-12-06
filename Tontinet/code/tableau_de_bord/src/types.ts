// Formes des réponses de l'API TontiNet (voir serveur/tontinet/api.py).

export type Phase = 'CREEE' | 'LANCEE' | 'TERMINEE'
export type EtatTour = 'OUVERT' | 'VERSEMENT_EN_COURS' | 'VERSE'

export interface ResumeTontine { id: string; nom: string; phase: Phase }

export interface Membre {
  membre: string
  nom: string
  prenom: string
  age: number
  telephone: string // masqué (RG7)
  npi: string // masqué
  collecteur: string
  quartier: string
  profession: string
  signe: boolean
  en_conflit: boolean
  contexte: Record<string, number>
}

export interface Tour { numero: number; beneficiaire: string; etat: EtatTour; montant?: number }

export interface Tontine {
  id: string
  nom: string
  montant: number
  nb_membres: number
  frequence: string // voir FREQUENCES (calculs.ts)
  phase: Phase
  ordre: string[]
  tour_courant: number | null
  membres: Membre[]
  tours: Tour[]
}

export interface DetailTour {
  tour: number
  etat: EtatTour
  beneficiaire: string
  solde: number
  attendu: number
  payes: string[]
  manquants: string[]
}

export interface Cotisation {
  id: string
  tontine: string
  tour: number
  membre: string
  montant: number
  collecteur: string
  cree_le: string
}

export interface Collecteur {
  id: string
  nom: string
  tontines: string[]
  provisoire: boolean
  demande_reinit: string | null
}

export interface VersionFiche {
  nom: string
  prenom: string
  age: number
  telephone: string
  npi: string
  quartier: string
  profession: string
  collecteur: string
  auteur: string
  version: string
}

export interface FicheEnConflit { membre: string; contexte: Record<string, number>; versions: VersionFiche[] }

export interface Signalement {
  id: string
  collecteur: string
  membre?: string
  message: string
  cree_le: string
}

export interface EtatReplique {
  replique: string
  role: 'LEADER' | 'SUIVEUR' | 'CANDIDAT'
  terme: number
  leader: string | null
  commit: number
  cotisations: number
}

/** Ce que le tableau affiche d'une tontine : sa fiche, ses cotisations, ses tours. */
export interface VueTontine {
  tontine: Tontine
  cotisations: Cotisation[]
  tours: Record<number, DetailTour>
  conflits: FicheEnConflit[]
  signalements: Signalement[]
}

/** Message reçu sur le flux temps réel (MQTT). */
export interface Evenement {
  type: string
  id_evenement?: string
  tontine?: string
  tour?: number
  membre?: string
  beneficiaire?: string
  montant?: number
  collecteur?: string
  champs?: string[]
  par?: string
  message?: string
  recu_le: number
  sujet: string
}
