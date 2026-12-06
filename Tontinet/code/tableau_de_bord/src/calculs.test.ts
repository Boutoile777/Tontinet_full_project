import { describe, expect, it } from 'vitest'
import { activite, comptees, lireMontant, parCollecteur } from './calculs'
import type { Cotisation } from './types'

const c = (id: string, membre: string, tour = 1, collecteur = 'koffi', cree_le = '2026-12-06T10:00:00'): Cotisation =>
  ({ id, tontine: 't', tour, membre, montant: 2000, collecteur, cree_le })

describe('comptees', () => {
  it('garde une cotisation par tour et par membre (la plus petite id, comme le serveur)', () => {
    const r = comptees([c('b', 'awa'), c('a', 'awa'), c('c', 'awa', 2)])
    expect(r.map((x) => x.id).sort()).toEqual(['a', 'c'])
  })
})

describe('parCollecteur', () => {
  it('additionne sans les doublons, du plus grand au plus petit', () => {
    const r = parCollecteur([c('1', 'awa'), c('2', 'awa'), c('3', 'fatou', 1, 'ama'), c('4', 'rachida', 1, 'ama')])
    expect(r).toEqual([
      { collecteur: 'ama', total: 4000, nombre: 2 },
      { collecteur: 'koffi', total: 2000, nombre: 1 },
    ])
  })
})

describe('activite', () => {
  it('compte par jour sur 14 jours, aujourd’hui en dernier', () => {
    const r = activite([c('1', 'a'), c('2', 'b'), c('3', 'c', 1, 'k', '2026-11-30T09:00:00'), c('4', 'd', 1, 'k', '2026-01-01')],
      14, new Date(2026, 11, 6))
    expect(r).toHaveLength(14)
    expect(r[13]).toMatchObject({ jour: '2026-12-06', nombre: 2, montant: 4000 })
    expect(r.find((j) => j.jour === '2026-11-30')?.nombre).toBe(1)
    expect(r.reduce((s, j) => s + j.nombre, 0)).toBe(3)
  })
})

describe('lireMontant', () => {
  it('accepte n’importe quel montant entier, espaces compris', () => {
    expect(lireMontant('2550')).toBe(2550)
    expect(lireMontant('12 500')).toBe(12500)
    expect(lireMontant('')).toBeNull()
  })
})
