# Wisp engine comparison: what each recognizer heard
Scored: 20 script readings from 7 sessions. Numbers count as heard however they're written ("$300" = "three hundred dollars"); fillers are ignored.

| | apple | parakeet-v2 | parakeet-v3 |
|---|---|---|---|
| Recognition accuracy | 89% (WER 10.7%) | 93% (WER 7.3%) | 93% (WER 6.7%) |
| Sentences lost | 0 | 0 | 0 |
| Best or tied on | 10/20 | 15/20 | 15/20 |
| Median time per sentence | live | 55 ms | 64 ms |

Gate for building the Accurate model (at least 30% fewer word errors than Apple, no lost sentences):
- parakeet-v2: passes (32% fewer word errors than Apple, 0 sentence(s) lost)
- parakeet-v3: passes (38% fewer word errors than Apple, 0 sentence(s) lost)

## 1. Warm-up  ·  session 2026-10-20T18-27-55Z
- **Said:** Hey, just checking in on the project. Can you send me the latest update when you get a chance?
- **apple** (0%): Hey, just checking in on the project. Can you send me the latest update when you get a chance?
- **parakeet-v2** (0%): Hey, just checking in on the project, can you send me the latest update when you get a chance?
- **parakeet-v3** (0%): Hey, just checking in on the project, can you send me the latest update when you get a chance?

## 2. Questions and punctuation  ·  session 2026-10-20T18-27-55Z
- **Said:** Did you see my last message? Are we still on for tomorrow, or should we move it? Let me know!
- **apple** (20%): Did you see my last message? Are we still on for tomorrow, or should we move it? Let me know. Numbers, money, and time.
  - extra ['numbers', 'money', 'and', 'time']
- **parakeet-v2** (0%): Did you see my last message? Are we still on for tomorrow? Or should we move it? Let me know.
- **parakeet-v3** (20%): Did you see my last message? Are we still on for tomorrow or should we move it? Let me know. Numbers, money and time.
  - extra ['numbers', 'money', 'and', 'time']

## 3. Numbers, money and time  ·  session 2026-10-20T18-27-55Z
- **Said:** The budget is three hundred dollars, and the call starts at ten thirty AM on the fifth floor.
- **apple** (0%): The budget is $300 and the call starts at 10.30 AM on the 5th floor.
- **parakeet-v2** (24%): Numbers, money and time: The budget is $300, and the call starts at 10:30 am on the fifth floor.
  - extra ['numbers', 'money', 'and', 'time']
- **parakeet-v3** (0%): The budget is $300 and the call starts at 10:30 a.m. on the fifth floor.

## 4. Names and terms (add Priya and Kubernetes to the Dictionary first)  ·  session 2026-10-20T18-28-45Z
- **Said:** Priya wants to move the Kubernetes cluster to the new region before Rohan reviews the Figma file.
- **apple** (12%): Priya wants to move the Kubernet's cluster to the new region before one reviews the Figma file. .
  - misheard ["kubernetes → kubernet's", 'rohan → 1']
- **parakeet-v2** (12%): Priya wants to move the Kubernetes cluster to the new region before open reviews of Figma file.
  - misheard ['rohan → open', 'the → of']
- **parakeet-v3** (18%): Priya wants to move the Kubernetes cluster to the new region before OpenRiews of Figma file.
  - misheard ['rohan reviews the → openriews of']

## 5. Fillers and stutters (say them on purpose)  ·  session 2026-10-20T18-28-45Z
- **Said:** Um, so I think, uh, the the onboarding flow needs a, um, clearer first screen.
- **apple** (17%): Um, so I think, uh, the the onboarding flow needs um, clearer for screen.
  - missed ['a']; misheard ['1 → for']
- **parakeet-v2** (17%): So I think uh the onboarding flow needs um clearer first screen
  - missed ['the', 'a']
- **parakeet-v3** (8%): So I think uh the the onboarding flow needs um clearer first screen.
  - missed ['a']

## 6. Scratch that (pause before saying it, alone)  ·  session 2026-10-20T18-29-24Z
- **Said:** Let's ship the update on Monday. ⏸ Scratch that. ⏸ Let's ship the update on Wednesday.
- **apple** (0%): Let's ship the update on Monday. Scratch that. Let's ship the update on Wednesday.
- **parakeet-v2** (0%): Let's ship the update on Monday. Scratch that. Let's ship the update on Wednesday.
- **parakeet-v3** (0%): Let's ship the update on Monday. Scratch that. Let's ship the update on Wednesday

## 7. Thinking out loud (natural pauses)  ·  session 2026-10-20T18-29-24Z
- **Said:** I've been thinking about the pricing page. ⏸ The headline is too long and the plans are hard to compare. ⏸ Maybe we lead with the free tier and put the comparison table right below it.
- **apple** (0%): I've been thinking about the pricing page. The headline is too long and the plans are hard to compare. Maybe we lead with the free tier and put the comparison table right below it.
- **parakeet-v2** (0%): I've been thinking about the pricing page. The headline is too long and the plans are hard to compare. Maybe we lead with the free tier and put the comparison table right below it.
- **parakeet-v3** (0%): I've been thinking about the pricing page. The headline is too long and the plans are hard to compare. Maybe we lead with the free tier and put the comparison table right below it.

## 9. Technical dictation  ·  session 2026-10-20T18-29-24Z
- **Said:** Open the terminal, run git status, then push the main branch and check that the build passes on GitHub.
- **apple** (5%): Open the terminal, run get status, then push the main branch and check that the build passes on GitHub.
  - misheard ['git → get']
- **parakeet-v2** (0%): Open the terminal, run git status, then push the main branch and check that the build passes on GitHub.
- **parakeet-v3** (5%): Open the terminal, run get status, then push the main branch and check that the build passes on GitHub.
  - misheard ['git → get']

## 11. Held-out: stack talk  ·  session 2026-10-20T18-30-13Z
- **Said:** We're moving the backend from Heroku to Vercel and switching the database to Supabase next sprint.
- **apple** (25%): We're moving the back end from Hiroku to Versale and switching the database to Superbase neck sprint.
  - misheard ['heroku → hiroku', 'vercel → versale', 'supabase next → superbase neck']
- **parakeet-v2** (25%): We're moving the backend from Heroku to Warsaw and switching the database to Superbase Nextprint.
  - misheard ['vercel → warsaw', 'supabase next sprint → superbase nextprint']
- **parakeet-v3** (12%): We're moving the backend from Heroku to Warcell and switching the database to superbase next sprint.
  - misheard ['vercel → warcell', 'supabase → superbase']

## 12. Held-out: git and terminal  ·  session 2026-10-20T18-30-13Z
- **Said:** Before you merge, run git pull, fix the conflicts, then open a pull request on GitHub.
- **apple** (25%): Before you merge, run, get pull, fix the conflicts, then open a pull request and get Hub.
  - misheard ['git → get', 'on github → and get hub']
- **parakeet-v2** (0%): Before you merge, run git pull, fix the conflicts, then open a pull request on GitHub.
- **parakeet-v3** (0%): Before you merge, run git pull, fix the conflicts, then open a pull request on GitHub.

## 13. Held-out: change of mind  ·  session 2026-10-20T18-30-13Z
- **Said:** Let's do the demo on Tuesday, scratch that. Let's do it on Thursday after the standup.
- **apple** (0%): Let's do the demo on Tuesday, scratch that. Let's do it on Thursday after the standup.
- **parakeet-v2** (0%): Let's do the demo on Tuesday. Scratch that, let's do it on Thursday after the standup.
- **parakeet-v3** (0%): Let's do the demo on Tuesday. Scratch that. Let's do it on Thursday after the stand up.

## 14. Held-out: acronyms and numbers  ·  session 2026-10-20T18-30-57Z
- **Said:** The API costs about two hundred dollars a month and our MRR just crossed fifty thousand.
- **apple** (14%): The API cost about $200 a month and our MRI just crossed 50,000.
  - misheard ['costs → cost', 'mrr → mri']
- **parakeet-v2** (0%): The API costs about $200 a month and our MRR just crossed 50,000.
- **parakeet-v3** (14%): The API costs about $200 a month and our MRR just costs $50,000.
  - misheard ['crossed → costs']; extra ['dollars']

## 15. Held-out: everyday words that are also tool names  ·  session 2026-10-20T18-30-57Z
- **Said:** Cut me some slack today and post the update in Slack when you react to the feedback.
- **apple** (0%): Cut me some slack today and post the update in Slack when you react to the feedback.
- **parakeet-v2** (0%): Cut me some Slack today and post the update in Slack when you react to the feedback.
- **parakeet-v3** (0%): Cut me some slack today and post the update in Slack when you react to the feedback.

## 16. Fast: one breath  ·  session 2026-10-20T18-30-57Z
- **Said:** So I talked to the design team and they want the new dashboard out before the end of the month, but honestly I think we need another week to test it properly.
- **apple** (3%): So I talked to the design team and they want the new dashboard out before the end of the month. But honestly, I think we need another week of to test it properly.
  - extra ['of']
- **parakeet-v2** (3%): So I talked to the design team and they want the new dashboard out before the end of the month. But honestly, I think we need another week of to test it properly.
  - extra ['of']
- **parakeet-v3** (3%): So I talked to the design team and they want the new dashboard out before the end of the month. But honestly, I think we need another week of to test it properly.
  - extra ['of']

## 17. Fast: instructions for a coding agent  ·  session 2026-10-20T18-31-36Z
- **Said:** Refactor the auth module to use the new token service, add tests for the expired token case, and then open a pull request against main.
- **apple** (24%): We factor the art module to use the new token service at test for the expired token case, and then open a pull request against Maine.
  - misheard ['refactor → we factor', 'auth → art', 'add tests → at test', 'main → maine']
- **parakeet-v2** (4%): Refactor the opt module to use the new token service, add tests for the expired token case, and then open a pull request against main.
  - misheard ['auth → opt']
- **parakeet-v3** (8%): Refactor the aut module to use the new token service, add test for the expired token case, and then open a pull request against main.
  - misheard ['auth → aut', 'tests → test']

## 18. Fast: your tools  ·  session 2026-10-20T18-31-36Z
- **Said:** Use ElevenLabs for the voiceover, render the clips in Seedance, pull the scraped data from Apify, and save the final cut to Google Drive.
- **apple** (38%): It was 11 laps for the VoiceOver, render the clips and seat dance, pull the scrape data from API, and save the final cut to Google Drive.
  - misheard ['use elevenlabs → it was 11 laps', 'in seedance → and seat dance', 'scraped → scrape', 'apify → api']
- **parakeet-v2** (29%): Use 11 laps for the voiceover, render the clips and seed dance, pull the scrape data from api and save the final cut to Google Drive.
  - misheard ['elevenlabs → 11 laps', 'in seedance → and seed dance', 'scraped → scrape', 'apify → api']
- **parakeet-v3** (29%): Use 11 laps for the voiceover, render the clips and seed dance, pull the scrape data from AP5 and save the final cut to Google Drive.
  - misheard ['elevenlabs → 11 laps', 'in seedance → and seed dance', 'scraped → scrape', 'apify → ap5']

## 19. Fast: numbers and times  ·  session 2026-10-20T18-31-36Z
- **Said:** The call moved to four fifteen on Friday, the budget went up to twelve hundred dollars, and we need three more designers by March.
- **apple** (9%): The call moved to 415 on Friday. The budget went up to $1200 and we need 3 more designers by March.
  - misheard ['4 15 → 415']
- **parakeet-v2** (9%): The call moved to 4:15 on Friday. The watch it went up to $1,200 and we need three more designers by March.
  - misheard ['budget → watch it']
- **parakeet-v3** (0%): The call moved to four fifteen on Friday. The budget went up to twelve hundred dollars, and we need three more designers by March.

## 20. Fast: casual reply  ·  session 2026-10-20T18-32-26Z
- **Said:** Yeah no I get it, just send it over whenever you can and I'll take a look tonight, no rush at all.
- **apple** (0%): Yeah, no, I get it. Just send it over whenever you can, and I'll take a look tonight. No rush at all.
- **parakeet-v2** (9%): Yeah, I know, I get it. Just send it over whenever you can and I'll take a look tonight, no rush at all.
  - misheard ['no → i know']
- **parakeet-v3** (0%): Yeah no I get it. Just send it uh over whenever you can and I'll take a look tonight, no rush at all.

## 21. Fast: back-to-back sentences  ·  session 2026-10-20T18-32-26Z
- **Said:** Okay, first, update the pricing page. ⏸ Second, email the beta users about the new build. ⏸ Third, book a call with the investors for next week.
- **apple** (4%): Okay, 1st update, the pricing page. Second, email the beta users about the new build. Third, book call with the investors for next week.
  - missed ['a']
- **parakeet-v2** (4%): Okay, first update the pricing page. Second, email the B-Ra users about the new build. Third, book a call with the investors for next week
  - misheard ['beta → bra']
- **parakeet-v3** (4%): Okay, first update the pricing page. Second, email the BRI users about the new build. Third, book a call with the investors for next week.
  - misheard ['beta → bri']

## 22. Fast: run-on with names  ·  session 2026-10-20T18-32-26Z
- **Said:** I think we should push the launch to next Wednesday because the Supabase migration isn't done yet and the Vercel preview keeps failing on the image uploads.
- **apple** (19%): I think we should push the launch to next Wednesday because the super base migration isn't done yet, and the Versell review keeps failing on the image upload.
  - misheard ['supabase → super base', 'vercel preview → versell review', 'uploads → upload']
- **parakeet-v2** (11%): I think we should push the launch to next Wednesday because the Superbase migration isn't done yet and the Worcel preview keeps failing on the image upload.
  - misheard ['supabase → superbase', 'vercel → worcel', 'uploads → upload']
- **parakeet-v3** (11%): I think we should push the launch to next Wednesday because the superbase migration isn't done yet and the Worcell preview keeps failing on the image upload.
  - misheard ['supabase → superbase', 'vercel → worcell', 'uploads → upload']

