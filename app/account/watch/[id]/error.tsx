"use client";
export default function ErrorPage({reset}:{error:Error;reset:()=>void}){return <main className="anime-browse"><section className="management-card space-y-3" role="alert"><p>Playback authorization could not be verified.</p><button className="secondary-button" onClick={reset}>Retry</button></section></main>;}
