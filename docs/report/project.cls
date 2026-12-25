% Adapted from SVUIT/report-templates, specialized-project/project.cls (f85b674).
\NeedsTeXFormat{LaTeX2e}
\ProvidesClass{project}[2026/12/18 UIT course project]
\DeclareOption*{\PassOptionsToClass{\CurrentOption}{memoir}}
\ProcessOptions\relax
\LoadClass[12pt,a4paper,openany]{memoir}
\RequirePackage{lmodern,fontspec,amsmath,amssymb,graphicx,geometry,tabularx,float,xcolor,eso-pic,listings,indentfirst}
\RequirePackage[unicode,hidelinks,bookmarksnumbered]{hyperref}
\IfFontExistsTF{Times New Roman}{\setmainfont{Times New Roman}}{\setmainfont{TeX Gyre Termes}}
\setmonofont{Latin Modern Mono}[Scale=0.88,AutoFakeBold=1.5]
\geometry{margin=2.54cm,headheight=19pt,headsep=18pt,footskip=36pt}
\let\baseSize\normalsize
\renewcommand{\normalsize}{\baseSize\fontsize{13bp}{17.2bp}\selectfont}
\normalsize
\setlength{\parindent}{1.27cm}
\setlength{\parskip}{9bp plus 1bp minus 2bp}
\setlength{\emergencystretch}{1.4em}
\setlength{\intextsep}{9pt plus 2pt minus 2pt}
\raggedbottom
\clubpenalty=9000 \widowpenalty=9000
\newcommand{\uniname}[1]{\def\@uniname{#1}}
\newcommand{\deptname}[1]{\def\@deptname{#1}}
\newcommand{\reporttype}[1]{\def\@reporttype{#1}}
\newcommand{\course}[1]{\def\@course{#1}}
\newcommand{\supervisorname}[1]{\def\@supervisorname{#1}}
\newcommand{\stunamewithid}[1]{\def\@stunamewithid{#1}}
\definecolor{uit}{HTML}{215E99}
\newcommand{\coverpage}{%
  \thispagestyle{empty}
  \AddToShipoutPictureBG*{\AtPageLowerLeft{\color{uit}\setlength{\fboxsep}{0pt}%
    \put(24,24){\linethickness{1.1bp}\framebox(\LenToUnit{\dimexpr\paperwidth-48bp},\LenToUnit{\dimexpr\paperheight-48bp}){}}%
    \put(28,28){\linethickness{3.2bp}\framebox(\LenToUnit{\dimexpr\paperwidth-56bp},\LenToUnit{\dimexpr\paperheight-56bp}){}}}}%
  \begingroup\setlength{\parindent}{0pt}\setlength{\parskip}{10bp}
  {\centering\bfseries
  {\fontsize{15bp}{20bp}\selectfont\@uniname\par}
  {\fontsize{18bp}{23bp}\selectfont\@deptname\par}
  \vspace{9mm}\includegraphics[width=5.4126cm]{graphics/uit.png}\par\vspace{10mm}
  {\fontsize{20bp}{26bp}\selectfont\@reporttype\par}
  \vspace{4mm}
  {\fontsize{23bp}{31bp}\selectfont\@title\par}}
  \vspace{22mm}
  {\fontsize{17bp}{25bp}\selectfont
  \textbf{Giảng viên hướng dẫn:} \@supervisorname\par
  \textbf{Sinh viên thực hiện:}\par
  \hspace*{1.27cm}\@stunamewithid\par}
  \endgroup\clearpage}
\makepagestyle{uit}
\makeoddhead{uit}{\small Báo cáo Đồ án \ifx\@course\@empty môn học\else\@course\fi}{}{\small Huỳnh Nhật Phát (24521294)}
\makeevenhead{uit}{\small Huỳnh Nhật Phát (24521294)}{}{\small Báo cáo Đồ án \ifx\@course\@empty môn học\else\@course\fi}
\makeoddfoot{uit}{}{\thepage}{}
\makeevenfoot{uit}{}{\thepage}{}
\pagestyle{uit}\aliaspagestyle{chapter}{uit}
\renewcommand{\chaptername}{Chương}
\renewcommand{\thechapter}{\Roman{chapter}}
\renewcommand{\thesection}{\arabic{chapter}.\arabic{section}}
\renewcommand{\thesubsection}{\arabic{chapter}.\arabic{section}.\arabic{subsection}}
\setsecnumformat{\csname the#1\endcsname.\enspace}
\setsecnumdepth{subsection}\settocdepth{subsection}
\setlength{\cftsectionnumwidth}{2.6em}
\setlength{\cftsubsectionindent}{1.8em}
\setlength{\cftsubsectionnumwidth}{3.4em}
\makechapterstyle{uit}{%
  \setlength{\beforechapskip}{5pt}\setlength{\afterchapskip}{10pt}
  \renewcommand{\chapnamefont}{\centering\bfseries\fontsize{16bp}{22bp}\selectfont}
  \renewcommand{\chapnumfont}{\chapnamefont}\renewcommand{\chaptitlefont}{\chapnamefont}
  \renewcommand{\afterchapternum}{.\space}}
\chapterstyle{uit}
\setsecheadstyle{\bfseries\fontsize{15bp}{19bp}\selectfont\raggedright}
\setsubsecheadstyle{\bfseries\fontsize{14bp}{18bp}\selectfont\raggedright}
\setbeforesecskip{-9pt}\setaftersecskip{3pt}
\setbeforesubsecskip{-7pt}\setaftersubsecskip{2pt}
\counterwithout{figure}{chapter}\counterwithout{table}{chapter}
\renewcommand{\figurename}{Hình}\renewcommand{\tablename}{Bảng}
\renewcommand{\contentsname}{MỤC LỤC}
\renewcommand{\listfigurename}{DANH MỤC HÌNH}
\renewcommand{\listtablename}{DANH MỤC BẢNG}
\renewcommand{\bibname}{TÀI LIỆU THAM KHẢO}
\renewcommand{\cftchapterpresnum}{Chương }
\renewcommand{\cftchapteraftersnum}{.}\setlength{\cftchapternumwidth}{5.6em}
\renewcommand{\cftchapterleader}{\cftdotfill{\cftdotsep}}
\renewcommand{\cftsectionaftersnum}{.}\renewcommand{\cftsubsectionaftersnum}{.}
\renewcommand{\cftfigurepresnum}{Hình }\renewcommand{\cfttablepresnum}{Bảng }
\renewcommand{\cftfigureaftersnum}{.}\renewcommand{\cfttableaftersnum}{.}
\setlength{\cftfigurenumwidth}{4.2em}\setlength{\cfttablenumwidth}{4.2em}
\setlength{\cftfigureindent}{0pt}\setlength{\cfttableindent}{0pt}
\setlength{\cftbeforefigureskip}{6pt}\setlength{\cftbeforetableskip}{6pt}
\newcommand{\capfont}{\itshape\fontsize{11bp}{14bp}\selectfont}
\captionnamefont{\capfont}\captiontitlefont{\capfont}\captiondelim{. }
\setlength{\abovecaptionskip}{6pt}
\newcommand{\id}[1]{\texttt{\detokenize{#1}}}
\newcommand{\tbl}{\centering\fontsize{11bp}{14bp}\selectfont\renewcommand{\arraystretch}{1.22}\setlength{\tabcolsep}{4.5pt}}
\newcolumntype{Y}{>{\raggedright\arraybackslash}X}
\definecolor{codebg}{HTML}{F7F9FA}
\definecolor{codeframe}{HTML}{B8C4CC}
\definecolor{codekw}{HTML}{192B38}
\definecolor{codecmt}{HTML}{4A5B68}
\lstdefinestyle{verilogrtl}{
  language=Verilog,
  basicstyle=\ttfamily\fontsize{9.5bp}{12bp}\selectfont,
  keywordstyle=\bfseries\color{codekw},
  commentstyle=\itshape\color{codecmt},
  backgroundcolor=\color{codebg},
  frame=single,
  rulecolor=\color{codeframe},
  framerule=0.5pt,
  framesep=5pt,
  xleftmargin=4pt,
  xrightmargin=4pt,
  aboveskip=6pt,
  belowskip=6pt,
  columns=fullflexible,
  keepspaces=true,
  showstringspaces=false,
  breaklines=true
}
