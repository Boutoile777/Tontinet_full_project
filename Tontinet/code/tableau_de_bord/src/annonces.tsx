// Messages éphémères en bas à droite : actions réussies, erreurs, événements reçus.
import { CheckCircle2, CircleAlert, Radio } from 'lucide-react'
import { createContext, useCallback, useContext, useState, type ReactNode } from 'react'
import { cx } from './ui'

type Genre = 'succes' | 'erreur' | 'direct'
interface Annonce { id: number; genre: Genre; titre: string; texte?: string }

const Contexte = createContext<(genre: Genre, titre: string, texte?: string) => void>(() => {})
export const useAnnoncer = () => useContext(Contexte)

let suivant = 1

export function Annonces({ children }: { children: ReactNode }) {
  const [liste, setListe] = useState<Annonce[]>([])
  const annoncer = useCallback((genre: Genre, titre: string, texte?: string) => {
    const id = suivant++
    setListe((l) => [...l.slice(-3), { id, genre, titre, texte }])
    setTimeout(() => setListe((l) => l.filter((a) => a.id !== id)), genre === 'erreur' ? 7000 : 5000)
  }, [])
  return (
    <Contexte.Provider value={annoncer}>
      {children}
      <div className="pointer-events-none fixed right-5 bottom-5 z-[60] flex w-[360px] flex-col gap-2" aria-live="polite">
        {liste.map((a) => (
          <div key={a.id} className="arrivee pointer-events-auto flex gap-3 rounded-xl border border-bordure bg-carte p-3.5 shadow-xl">
            <span className={cx('mt-0.5', a.genre === 'succes' && 'text-succes', a.genre === 'erreur' && 'text-alerte', a.genre === 'direct' && 'text-primaire')}>
              {a.genre === 'succes' ? <CheckCircle2 size={18} /> : a.genre === 'erreur' ? <CircleAlert size={18} /> : <Radio size={18} />}
            </span>
            <div className="min-w-0 text-sm">
              <p className="font-semibold">{a.titre}</p>
              {a.texte && <p className="mt-0.5 text-attenue">{a.texte}</p>}
            </div>
          </div>
        ))}
      </div>
    </Contexte.Provider>
  )
}
