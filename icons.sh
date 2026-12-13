cd ~/cde/programs/icons
for f in DtABabF.m.bm DtABalF.m.bm DtABarF.m.bm DtABatF.m.bm DtABatW.m.bm DtMail.m.bm DtMail.m.pm DtMail.t.bm DtMail.t_m.bm; do
  curl -fsSL -o "$f" "https://raw.githubusercontent.com/cdesktopenv/cde/master/cde/programs/icons/$f"
done
cd ~/cde && make