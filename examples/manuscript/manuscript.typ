#import "rep.typ": rep, rep-table

#set page(paper: "a4", margin: 2.5cm, numbering: none)
#set text(size: 11pt)
#set par(justify: true)
#show figure.where(kind: table): set figure.caption(position: top)

= Results

Mean reaction times are shown in @tbl-means. A 2 (previous trial: congruent, incongruent) ×
2 (current trial: congruent, incongruent) repeated-measures ANOVA across #rep("n_subj")
participants (@tbl-anova) showed a congruency effect, #rep("aov.currentcongruency"), no main
effect of the previous trial, #rep("aov.previouscongruency"), and an interaction between the
two factors, #rep("aov.previouscongruency_x_currentcongruency"). The congruency effect
(congruent − incongruent) was larger after congruent trials (#rep("ce.congruent.diff")\;
#rep("ce.congruent")) than after incongruent trials (#rep("ce.incongruent.diff")\;
#rep("ce.incongruent")), the typical congruency sequence effect.

#rep-table("cell_means")

#rep-table("anova")
