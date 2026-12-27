import com.grapsee.notes.EditableSvgCurves;
import javax.xml.parsers.DocumentBuilderFactory;
import javax.xml.transform.TransformerFactory;
import javax.xml.transform.dom.DOMSource;
import javax.xml.transform.stream.StreamResult;
import java.io.File;
import org.w3c.dom.Element;

// Host proof for the production path decoder/encoder. Run only with the adjacent fixture.
class CurveRoundtrip {
    public static void main(String[] args)throws Exception{
        var p=DocumentBuilderFactory.newInstance();p.setFeature("http://apache.org/xml/features/disallow-doctype-decl",true);
        var doc=p.newDocumentBuilder().parse(new File(args[0]));var paths=doc.getElementsByTagName("path");
        for(int i=0;i<paths.getLength();i++){
            var path=(Element)paths.item(i);var codec=EditableSvgCurves.INSTANCE;
            var geometry=codec.parse(path.getAttribute("d"));var encoded=codec.encode(geometry.getContours(),1.0,1.0);
            if(!codec.parse(encoded).equals(geometry))throw new AssertionError("Editable geometry changed: "+path.getAttribute("id"));
            path.setAttribute("d",encoded);
        }
        TransformerFactory.newInstance().newTransformer().transform(new DOMSource(doc),new StreamResult(new File(args[1])));
    }
}
