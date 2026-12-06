// Flux temps réel : MQTT sur WebSocket (wss://…/mqtt, relayé par Nginx vers
// Mosquitto). Les identifiants sont demandés au serveur après la connexion de
// l'organisatrice : rien n'est écrit dans le code de la page. Le compte
// `organisatrice` ne peut que LIRE les événements et les signalements.
import mqtt from 'mqtt'
import { useEffect, useRef, useState } from 'react'
import { appel } from './api'
import type { Evenement } from './types'

export type EtatFlux = 'connexion' | 'direct' | 'coupe'

interface AccesMqtt { utilisateur: string; mot_de_passe: string; chemin: string; sujets: string[] }

export function useTempsReel(surEvenement: (e: Evenement) => void) {
  const [etat, setEtat] = useState<EtatFlux>('connexion')
  const [fil, setFil] = useState<Evenement[]>([])
  const rappel = useRef(surEvenement)
  rappel.current = surEvenement

  useEffect(() => {
    let client: mqtt.MqttClient | null = null
    let fini = false
    const vus = new Set<string>()
    ;(async () => {
      let acces: AccesMqtt
      try {
        acces = await appel<AccesMqtt>('GET', '/organisatrice/mqtt')
      } catch {
        setEtat('coupe')
        return
      }
      if (fini) return
      const protocole = location.protocol === 'https:' ? 'wss' : 'ws'
      client = mqtt.connect(`${protocole}://${location.host}${acces.chemin}`, {
        username: acces.utilisateur,
        password: acces.mot_de_passe,
        clientId: `tableau-${Math.random().toString(16).slice(2, 10)}`,
        reconnectPeriod: 3000,
        connectTimeout: 8000,
      })
      client.on('connect', () => {
        setEtat('direct')
        client?.subscribe(acces.sujets, { qos: 1 })
      })
      client.on('offline', () => setEtat('coupe'))
      client.on('close', () => setEtat((e) => (e === 'direct' ? 'coupe' : e)))
      client.on('error', () => setEtat('coupe'))
      client.on('message', (sujet, charge) => {
        let corps: Omit<Evenement, 'recu_le' | 'sujet'>
        try {
          corps = JSON.parse(charge.toString())
        } catch {
          return
        }
        // QoS 1 : un message peut arriver deux fois. On le garde une seule fois.
        const cle = corps.id_evenement ?? `${sujet}:${charge.toString()}`
        if (vus.has(cle)) return
        vus.add(cle)
        const e: Evenement = { ...corps, type: corps.type ?? (sujet.endsWith('/signalements') ? 'signalement' : 'evenement'),
          sujet, recu_le: Date.now() }
        setFil((f) => [e, ...f].slice(0, 60))
        rappel.current(e)
      })
    })()
    return () => {
      fini = true
      client?.end(true)
    }
  }, [])

  return { etat, fil }
}
