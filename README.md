# 1. Convert all .raw files in a folder to .mzXML (writes to the same folder by default with vendor peak picking / centroiding enabled)
path/to/raw2mzxml.sh /path/to/your_raw_folder

# 2. Specify a separate output folder
/path/to/raw2mzxml.sh /path/to/your_raw_folder /path/to/output_folder

# 3. Preserve profile spectra (disable centroiding / peak picking) by adding --profile
path/to/raw2mzxml.sh /path/to/your_raw_folder --profile