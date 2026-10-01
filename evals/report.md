# Wisp dictation eval
Sessions scored: 22 (scripts 1, 2, 3, 4, 5, 6, 7, 8, 9, 10, 11, 12, 13, 14, 15)
- **Recognition accuracy:** 83% (average word error rate 17.4%)
- **Output accuracy:** 82% (average word error rate 17.5%); exact matches 1/22
- **Time to text:** median 2.2s from the last recognized word to typed text (mostly the pause setting)

## 1. Warm-up  ·  session 2026-10-01T17-07-09Z
- **Said:** Hey, just checking in on the project. Can you send me the latest update when you get a chance?
- **Heard:** Hey, just checking in on the project, can you send me the latest update when you get a chance?
- **Typed:** Hey, just checking in on the project, can you send me the latest update when you get a chance?
- **Expected:** Hey, just checking in on the project. Can you send me the latest update when you get a chance?
- Recognition: 0% word errors
- Output: 0% word errors
- Timing: typed 0.0s after the last word was recognized

## 2. Questions and punctuation  ·  session 2026-10-01T17-07-09Z
- **Said:** Did you see my last message? Are we still on for tomorrow, or should we move it? Let me know!
- **Heard:** Did you see my last message? Are we still on for tomorrow or should we move it? Let me know.
- **Typed:** Did you see my last message? Are we still on for tomorrow or should we move it? Let me know.
- **Expected:** Did you see my last message? Are we still on for tomorrow, or should we move it? Let me know!
- Recognition: 0% word errors
- Output: 0% word errors
- Timing: typed 0.0s after the last word was recognized

## 3. Numbers, money and time  ·  session 2026-10-01T17-07-09Z
- **Said:** The budget is three hundred dollars, and the call starts at ten thirty AM on the fifth floor.
- **Heard:** The budget is $300 and the call starts at 1030 AM on the 5th floor.
- **Typed:** The budget is $300 and the call starts at 10:30 AM on the 5th floor.
- **Expected:** The budget is $300, and the call starts at 10:30 AM on the fifth floor.
- Recognition: 33% word errors; misheard ['three hundred dollars → $300', 'ten thirty → 1030', 'fifth → 5th']
- Output: 7% word errors; wrong ['fifth → 5th']
- Timing: typed 1.9s after the last word was recognized

## 4. Names and terms (add Priya and Kubernetes to the Dictionary first)  ·  session 2026-10-01T17-07-09Z
- **Said:** Priya wants to move the Kubernetes cluster to the new region before Rohan reviews the Figma file.
- **Heard:** Priya wants to know and move the Kubernetis cluster to the new region before Rohan reviews the figma file.
- **Typed:** Priya wants to know and move the Kubernetis cluster to the new region before Rohan reviews the figma file.
- **Expected:** Priya wants to move the Kubernetes cluster to the new region before Rohan reviews the Figma file.
- Recognition: 18% word errors; misheard ['kubernetes → kubernetis']; extra ['know', 'and']
- Output: 18% word errors; wrong ['kubernetes → kubernetis']; extra ['know', 'and']
- Timing: typed 2.0s after the last word was recognized

## 5. Fillers and stutters (say them on purpose)  ·  session 2026-10-01T17-07-09Z
- **Said:** Um, so I think, uh, the the onboarding flow needs a, um, clearer first screen.
- **Heard:** Ah, so I think, uh, the onboarding flow needs a clearer for screen.
- **Typed:** So I think the onboarding flow needs a clearer for screen.
- **Expected:** So I think the onboarding flow needs a clearer first screen.
- Recognition: 17% word errors; missed ['the']; misheard ['first → for']
- Output: 9% word errors; wrong ['first → for']
- Timing: typed 2.0s after the last word was recognized

## 8. Long message, one breath  ·  session 2026-10-01T17-07-09Z
- **Said:** Quick summary of today: we fixed the login bug, shipped the new settings screen, and started on analytics, which should be ready for review by Thursday afternoon if nothing else comes up.
- **Heard:** Quick summary of today, we fixed the login bug, ship the new settings, screen, and start it on analytics, which should be ready for review by Thursday afternoon if nothing else comes up.
- **Typed:** Quick summary of today, we fixed the login bug, ship the new settings, screen, and start it on analytics, which should be ready for review by Thursday afternoon if nothing else comes up.
- **Expected:** Quick summary of today: we fixed the login bug, shipped the new settings screen, and started on analytics, which should be ready for review by Thursday afternoon if nothing else comes up.
- Recognition: 12% word errors; misheard ['today: → today', 'shipped → ship', 'started → start it']
- Output: 12% word errors; wrong ['today: → today', 'shipped → ship', 'started → start it']
- Timing: typed 2.0s after the last word was recognized

## 9. Technical dictation  ·  session 2026-10-01T17-07-09Z
- **Said:** Open the terminal, run git status, then push the main branch and check that the build passes on GitHub.
- **Heard:** Open the terminal, run, get status, then push the main branch and check that the build passes on GitHub.
- **Typed:** Open the terminal, run, get status, then push the main branch and check that the build passes on GitHub.
- **Expected:** Open the terminal, run git status, then push the main branch and check that the build passes on GitHub.
- Recognition: 5% word errors; misheard ['git → get']
- Output: 5% word errors; wrong ['git → get']
- Timing: typed 2.0s after the last word was recognized

## 6. Scratch that (pause before saying it, alone)  ·  session 2026-10-01T17-07-09Z
- **Said:** Let's ship the update on Monday. ⏸ Scratch that. ⏸ Let's ship the update on Wednesday.
- **Heard:** Let's ship the update on Monday, scratch that. Let's ship the update on Wednesday.
- **Typed:** Let's ship the update on Monday, scratch that. Let's ship the update on Wednesday.
- **Expected:** Let's ship the update on Wednesday.
- Recognition: 0% word errors
- Output: 133% word errors; extra ["let's", 'ship', 'the', 'update', 'on', 'monday', 'scratch', 'that']
- Timing: typed 3.5s after the last word was recognized

## 7. Thinking out loud (natural pauses)  ·  session 2026-10-01T17-07-09Z
- **Said:** I've been thinking about the pricing page. ⏸ The headline is too long and the plans are hard to compare. ⏸ Maybe we lead with the free tier and put the comparison table right below it.
- **Heard:** I've been thinking about the pricing change. Sorry, pricing page. The headline is too long and the plans are hard to compare. Maybe we lead with the free tier and put the comparison table right below it.
- **Typed:** I've been thinking about the pricing change. Sorry, pricing page. The headline is too long and the plans are hard to compare. Maybe we lead with the free tier and put the comparison table right below it.
- **Expected:** I've been thinking about the pricing page. The headline is too long and the plans are hard to compare. Maybe we lead with the free tier and put the comparison table right below it.
- Recognition: 9% word errors; extra ['pricing', 'change', 'sorry']
- Output: 9% word errors; extra ['pricing', 'change', 'sorry']
- Timing: typed 2.0s after the last word was recognized

## 10. Fast and casual  ·  session 2026-10-01T17-07-09Z
- **Said:** Yeah sounds good, I'll grab coffee on the way. ⏸ Want anything? ⏸ Oh and remind me to call mom tonight.
- **Heard:** Yeah, sounds good. Grab coffee on the way. Want anything? Oh, and remind me to call mom tonight.
- **Typed:** Yeah, sounds good. Grab coffee on the way. Want anything? Oh, and remind me to call mom tonight.
- **Expected:** Yeah, sounds good, I'll grab coffee on the way. Want anything? Oh, and remind me to call mom tonight.
- Recognition: 5% word errors; missed ["i'll"]
- Output: 5% word errors; missing ["i'll"]
- Timing: typed 2.0s after the last word was recognized; session closed 20s after the last insert

## 11. Held-out: stack talk  ·  session 2026-10-01T18-12-16Z
- **Said:** We're moving the backend from Heroku to Vercel and switching the database to Supabase next sprint.
- **Heard:** Removing the backend from Hiroku to Versal and switching the database to Superbase, next print.
- **Typed:** Removing the backend from Heroku to Versal and switching the database to Superbase, next print.
- **Expected:** We're moving the backend from Heroku to Vercel and switching the database to Supabase next sprint.
- Recognition: 38% word errors; misheard ["we're moving → removing", 'heroku → hiroku', 'vercel → versal', 'supabase → superbase', 'sprint → print']
- Output: 31% word errors; wrong ["we're moving → removing", 'vercel → versal', 'supabase → superbase', 'sprint → print']
- Timing: typed 2.2s after the last word was recognized

## 12. Held-out: git and terminal  ·  session 2026-10-01T18-12-16Z
- **Said:** Before you merge, run git pull, fix the conflicts, then open a pull request on GitHub.
- **Heard:** Before you merge, get pull, run, get pull, fix the conflicts, then open a pull request on GitHub.
- **Typed:** Before you merge, git pull, run, git pull, fix the conflicts, then open a pull request on GitHub.
- **Expected:** Before you merge, run git pull, fix the conflicts, then open a pull request on GitHub.
- Recognition: 19% word errors; misheard ['git → get']; extra ['get', 'pull']
- Output: 12% word errors; extra ['git', 'pull']
- Timing: typed 2.2s after the last word was recognized; session closed 0s after the last insert

## 11. Held-out: stack talk  ·  session 2026-10-01T18-12-47Z
- **Said:** We're moving the backend from Heroku to Vercel and switching the database to Supabase next sprint.
- **Heard:** We're moving the back end from Hiroku to Versaill and switching the database to Superbase next sprint.
- **Typed:** We're moving the back end from Heroku to Versaill and switching the database to Superbase next sprint.
- **Expected:** We're moving the backend from Heroku to Vercel and switching the database to Supabase next sprint.
- Recognition: 19% word errors; misheard ['heroku → hiroku', 'vercel → versaill', 'supabase → superbase']
- Output: 12% word errors; wrong ['vercel → versaill', 'supabase → superbase']
- Timing: typed 28.0s after the last word was recognized

## 12. Held-out: git and terminal  ·  session 2026-10-01T18-12-47Z
- **Said:** Before you merge, run git pull, fix the conflicts, then open a pull request on GitHub.
- **Heard:** Before you merge, run, get pull, fix the conflicts, then open a pull request on GitHub.
- **Typed:** Before you merge, run, git pull, fix the conflicts, then open a pull request on GitHub.
- **Expected:** Before you merge, run git pull, fix the conflicts, then open a pull request on GitHub.
- Recognition: 6% word errors; misheard ['git → get']
- Output: 0% word errors
- Timing: typed 22.3s after the last word was recognized

## 13. Held-out: change of mind  ·  session 2026-10-01T18-12-47Z
- **Said:** Let's do the demo on Tuesday, scratch that. Let's do it on Thursday after the standup.
- **Heard:** Let's do the demo on Tuesday, scratch that. Let's do it on Thursday after the standup.
- **Typed:** Let's do it on Thursday after the standup.
- **Expected:** Let's do it on Thursday after the standup.
- Recognition: 0% word errors
- Output: 0% word errors  ✓ exact
- Timing: typed 17.5s after the last word was recognized

## 14. Held-out: acronyms and numbers  ·  session 2026-10-01T18-12-47Z
- **Said:** The API costs about two hundred dollars a month and our MRR just crossed fifty thousand.
- **Heard:** The API costs about $200 a month, and our MRI just crossed 50,000.
- **Typed:** The API costs about $200 a month, and our MRI just crossed 50,000.
- **Expected:** The API costs about $200 a month and our MRR just crossed 50,000.
- Recognition: 38% word errors; misheard ['two hundred dollars → $200', 'mrr → mri', 'fifty thousand → 50 000']
- Output: 7% word errors; wrong ['mrr → mri']
- Timing: typed 10.8s after the last word was recognized

## 15. Held-out: everyday words that are also tool names  ·  session 2026-10-01T18-12-47Z
- **Said:** Cut me some slack today and post the update in Slack when you react to the feedback.
- **Heard:** Cut me some slack today and post the update in Slack when you react to the feedback. This one checks that every day, words still okay.
- **Typed:** Cut me some slack today and post the update in Slack when you react to the feedback. This one checks that every day, words still okay.
- **Expected:** Cut me some slack today and post the update in Slack when you react to the feedback.
- Recognition: 53% word errors; extra ['this', 'one', 'checks', 'that', 'every', 'day', 'words', 'still', 'okay']
- Output: 53% word errors; extra ['this', 'one', 'checks', 'that', 'every', 'day', 'words', 'still', 'okay']
- Timing: typed 2.2s after the last word was recognized; session closed 20s after the last insert

## 11. Held-out: stack talk  ·  session 2026-10-01T18-15-44Z
- **Said:** We're moving the backend from Heroku to Vercel and switching the database to Supabase next sprint.
- **Heard:** Removing the back end from Hiroku to Versil and switching database to Superbase, next sprint.
- **Typed:** Removing the back end from Heroku to Vercel and switching database to Supabase, next sprint.
- **Expected:** We're moving the backend from Heroku to Vercel and switching the database to Supabase next sprint.
- Recognition: 38% word errors; missed ['the']; misheard ["we're moving → removing", 'heroku → hiroku', 'vercel → versil', 'supabase → superbase']
- Output: 19% word errors; missing ['the']; wrong ["we're moving → removing"]
- Timing: typed 27.0s after the last word was recognized

## 12. Held-out: git and terminal  ·  session 2026-10-01T18-15-44Z
- **Said:** Before you merge, run git pull, fix the conflicts, then open a pull request on GitHub.
- **Heard:** Before you merge, run get pulled, fix the conflicts, and then open a pull request on GitHub.
- **Typed:** Before you merge, run get pulled, fix the conflicts, and then open a pull request on GitHub.
- **Expected:** Before you merge, run git pull, fix the conflicts, then open a pull request on GitHub.
- Recognition: 19% word errors; misheard ['git pull → get pulled']; extra ['and']
- Output: 19% word errors; wrong ['git pull → get pulled']; extra ['and']
- Timing: typed 21.3s after the last word was recognized

## 13. Held-out: change of mind  ·  session 2026-10-01T18-15-44Z
- **Said:** Let's do the demo on Tuesday, scratch that. Let's do it on Thursday after the standup.
- **Heard:** Let's do the demo on Tuesday, scratch that. Let's do it on Thursday after the stand-up.
- **Typed:** Let's do it on Thursday after the stand-up.
- **Expected:** Let's do it on Thursday after the standup.
- Recognition: 0% word errors
- Output: 0% word errors
- Timing: typed 16.6s after the last word was recognized

## 14. Held-out: acronyms and numbers  ·  session 2026-10-01T18-15-44Z
- **Said:** The API costs about two hundred dollars a month and our MRR just crossed fifty thousand.
- **Heard:** The API cost about $200 a month, and our MR just crossed $50,000.
- **Typed:** The API cost about $200 a month, and our MR just crossed $50,000.
- **Expected:** The API costs about $200 a month and our MRR just crossed 50,000.
- Recognition: 44% word errors; misheard ['costs → cost', 'two hundred dollars → $200', 'mrr → mr', 'fifty thousand → $50 000']
- Output: 21% word errors; wrong ['costs → cost', 'mrr → mr', '50 → $50']
- Timing: typed 9.8s after the last word was recognized

## 15. Held-out: everyday words that are also tool names  ·  session 2026-10-01T18-15-44Z
- **Said:** Cut me some slack today and post the update in Slack when you react to the feedback.
- **Heard:** Let's do cut me some slack today and post the update in Slack when you react to the feedback.
- **Typed:** Let's do cut me some slack today and post the update in Slack when you react to the feedback.
- **Expected:** Cut me some slack today and post the update in Slack when you react to the feedback.
- Recognition: 12% word errors; extra ["let's", 'do']
- Output: 12% word errors; extra ["let's", 'do']
- Timing: typed 2.1s after the last word was recognized; session closed 12s after the last insert

